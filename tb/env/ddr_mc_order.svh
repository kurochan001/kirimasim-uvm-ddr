// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The one order of all requests (section 5.5). The read requests stand in a known order among each other, and so do the
// write requests. The place of a read among the writes shows itself only in part, in two kinds of facts:
//   write_first(w, r)  the write request w stands before the read request r
//   read_first(r, w)   the read request r stands before the write request w
// They come from the handshakes on AXI, and from the commands to one line at the PHY interface. An order that has all of
// them exists if, and only if, no fact "w before r" meets a fact "r' before w'" with r <= r' and w' <= w: that would be a
// circle through the two known orders. So each new fact is compared with those of the other kind, over all lines.
class ddr_mc_order;
  int reads, writes;               // requests so far. They are numbered from 0

  // The facts of each kind, without those that follow from another one. From one to the next both numbers grow
  typedef struct {
    int r, w;
  } fact_t;
  protected fact_t after_writes[$], before_writes[$];

  function int add_write();
    return writes++;
  endfunction

  function int add_read(int writes_before);
    reads++;
    if (writes_before > 0) void'(write_first(writes_before - 1, reads - 1));
    return reads - 1;
  endfunction

  // So many writes certainly stand before the read r
  function int writes_before(int r);
    for (int n = after_writes.size() - 1; n >= 0; n--) if (after_writes[n].r <= r) return after_writes[n].w + 1;
    return 0;
  endfunction

  // At most so many writes stand before the read r
  function int writes_before_at_most(int r);
    writes_before_at_most = int'(32'h7fff_ffff);
    for (int n = before_writes.size() - 1; n >= 0; n--) begin
      if (before_writes[n].r < r) break;
      writes_before_at_most = before_writes[n].w;
    end
  endfunction

  // The first read that certainly stands behind the write w, or `reads`
  function int first_read_behind(int w);
    first_read_behind = reads;
    for (int n = after_writes.size() - 1; n >= 0; n--) begin
      if (after_writes[n].w < w) break;
      first_read_behind = after_writes[n].r;
    end
  endfunction

  // Both return 0 when no order has this fact and all the others. The fact is then forgotten, so that one mistake of the
  // design gives one message.
  function bit write_first(int w, int r);
    fact_t f;
    int    at;
    if (writes_before_at_most(r) <= w) return 1'b0;
    if (writes_before(r) > w) return 1'b1;
    f.r = r; f.w = w;
    at = after_writes.size();
    while (at > 0 && after_writes[at-1].r >= r) begin
      at--;
      if (after_writes[at].w <= w) after_writes.delete(at);
    end
    after_writes.insert(at, f);
    return 1'b1;
  endfunction

  function bit read_first(int r, int w);
    fact_t f;
    int    at;
    if (writes_before(r) > w) return 1'b0;
    if (writes_before_at_most(r) <= w) return 1'b1;
    f.r = r; f.w = w;
    at = before_writes.size();
    while (at > 0 && before_writes[at-1].w >= w) begin
      at--;
      if (before_writes[at].r <= r) before_writes.delete(at);
    end
    before_writes.insert(at, f);
    return 1'b1;
  endfunction

  function void clear();
    reads = 0; writes = 0;
    after_writes.delete(); before_writes.delete();
  endfunction
endclass

// How often each request is passed (section 5.6). One that stands behind it in the order of section 5.5 passes it when it gets its
// READ or WRITE first. In its own direction that is always known. Between the directions the order may stay open for ever, but it
// is one order for all requests, and it has to keep each of them at MAX_PASS passes. When a request gets its command, the number of
// those that went before it is final, so the limit says something about the order:
//   of a read r    at most n of the writes that went before it may stand behind it, so the last but n of them stands before r
//   of a write w   at most n of the reads that went before it may stand behind it, so the last but n of them stands before w
// Each is a fact as the ones above, and together they say no more and no less than the limits. So an order that keeps MAX_PASS
// exists if, and only if, none of the facts in `kept` contradicts another one. It does not matter which of them came first.
class ddr_mc_passes;
  ddr_mc_order known, kept;        // what section 5.5 and the ports say, and this together with what MAX_PASS says
  int          too_often[$];       // of the last serve(): the requests of its direction that it has passed once too often
  bit          no_order;           // of the last fact(), and of the last serve(): no order keeps MAX_PASS any more
  int          certain;            // of the last serve(): so often this request was passed for sure

  protected int open[2][$], passed[2][$];              // by direction: the requests without a command, and how often their own direction has passed them

  function new();
    known = new; kept = new;
  endfunction

  function int add_write(int finished_reads);
    add_write = known.add_write();
    void'(kept.add_write());
    if (finished_reads > 0) begin
      void'(known.read_first(finished_reads - 1, add_write));
      void'(kept.read_first(finished_reads - 1, add_write));
    end
    open[1].push_back(add_write); passed[1].push_back(0);
  endfunction

  function int add_read(int answered_writes);
    add_read = known.add_read(answered_writes);
    void'(kept.add_read(answered_writes));
    open[0].push_back(add_read); passed[0].push_back(0);
  endfunction

  // Two requests to one line. Returns 0 when section 5.5 forbids this order. MAX_PASS alone may forbid it, too
  function bit fact(bit write_is_first, int w, int r);
    no_order = 1'b0;
    if (!(write_is_first ? known.write_first(w, r) : known.read_first(r, w))) return 1'b0;
    no_order = !(write_is_first ? kept.write_first(w, r) : kept.read_first(r, w));
    return 1'b1;
  endfunction

  // So many requests of a direction have had their command, from the number `from` on
  protected function int served_from(bit write, int from);
    served_from = (write ? known.writes : known.reads) - from;
    for (int n = open[write].size() - 1; n >= 0; n--) if (open[write][n] >= from) served_from--; else break;
    if (served_from < 0) served_from = 0;
  endfunction

  // The last request of a direction that has had its command, but for `n` of them, or -1
  protected function int served_but(bit write, int n);
    served_but = (write ? known.writes : known.reads) - 1 - n;
    for (int k = open[write].size() - 1; k >= 0; k--) if (open[write][k] >= served_but) served_but--; else break;
    if (served_but < 0) served_but = -1;
  endfunction

  // The READ or WRITE of a request, after the facts that its line gives
  function void serve(bit write, int number, int limit);
    int at = 0, own, other;
    too_often.delete(); no_order = 1'b0;
    while (at < open[write].size() && open[write][at] < number) begin
      passed[write][at]++;
      if (passed[write][at] == limit + 1) too_often.push_back(open[write][at]);
      at++;
    end
    own = passed[write][at];
    open[write].delete(at); passed[write].delete(at);
    certain = own + (write ? served_from(1'b0, known.first_read_behind(number)) : served_from(1'b1, known.writes_before_at_most(number)));
    if (own > limit) return;       // it has been reported, and nothing more follows from it
    other = served_but(!write, limit - own);
    if (other >= 0) no_order = !(write ? kept.read_first(other, number) : kept.write_first(other, number));
  endfunction

  function void clear();
    known.clear(); kept.clear();
    foreach (open[d]) begin open[d].delete(); passed[d].delete(); end
    too_often.delete(); no_order = 1'b0; certain = 0;
  endfunction
endclass

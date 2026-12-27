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

  // For each read: so many writes stand before it at least, and so many at most
  protected int least[], most[];
  protected int least_up_to[];     // the greatest `least` of the reads up to this one, for those below `settled`
  protected int settled;           // the reads below it have been served, so their `least` does not change any more

  function int add_write();
    return writes++;
  endfunction

  function int add_read(int writes_before);
    if (reads == least.size()) begin
      int size = reads == 0 ? 256 : 2 * reads;
      least = new[size](least); most = new[size](most); least_up_to = new[size](least_up_to);
    end
    least[reads] = writes_before; most[reads] = int'(32'h7fff_ffff);
    return reads++;
  endfunction

  // So many writes certainly stand before the read r
  function int writes_before(int r);
    if (r < settled) return least_up_to[r];
    writes_before = settled > 0 ? least_up_to[settled - 1] : 0;
    for (int i = settled; i <= r; i++) if (least[i] > writes_before) writes_before = least[i];
  endfunction

  // At most so many writes stand before the read r
  function int writes_before_at_most(int r);
    writes_before_at_most = int'(32'h7fff_ffff);
    for (int i = r; i < reads; i++) if (most[i] < writes_before_at_most) writes_before_at_most = most[i];
  endfunction

  // Both return 0 when no order has this fact and all the others. The fact is then forgotten, so that one mistake of the
  // design gives one message.
  function bit write_first(int w, int r);
    if (writes_before_at_most(r) <= w) return 1'b0;
    if (least[r] < w + 1) least[r] = w + 1;
    return 1'b1;
  endfunction

  function bit read_first(int r, int w);
    if (writes_before(r) > w) return 1'b0;
    if (most[r] > w) most[r] = w;
    return 1'b1;
  endfunction

  // Every read below r has been served
  function void settle(int r);
    while (settled < r) begin
      least_up_to[settled] = settled > 0 && least_up_to[settled - 1] > least[settled] ? least_up_to[settled - 1] : least[settled];
      settled++;
    end
  endfunction

  function void clear();
    reads = 0; writes = 0; settled = 0;
    least.delete(); most.delete(); least_up_to.delete();
  endfunction
endclass

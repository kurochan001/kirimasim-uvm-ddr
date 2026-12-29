// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The distances between commands, for the coverage. For each command it says how far it stands from the first command of each row of
// section 5.7 that holds for it. It judges nothing: ddr_rules does that, and this class shares no code with it.
//
// A limit has the value that the registers had at its first command (5.7#23). So a command of an earlier time with a longer limit
// can hold a command back for longer than the last one does, and the one whose limit ends last is the one that counts.
class ddr_mc_distances;
  // The rows of the table. Two of them have two entries: ACTIVATE to the same bank and to REFRESH, and the last two letters S and L
  // stand for a bank of the other group and of the same group.
  typedef enum int {
    ACT_COL, ACT_PRE, ACT_ACT, ACT_REF, ACT_ACT_L, ACT_ACT_S, FOUR_ACTS, PRE_ACT, PRE_REF, PRE_MRS, RD_RD_L, RD_RD_S, WR_WR_L, WR_WR_S,
    RD_WR, WR_RD_L, WR_RD_S, RD_PRE, WR_PRE, REF_ANY
  } path_e;
  localparam int PATHS = 20;

  // The limits, from TIM0 to TIM3 and LAT
  typedef struct {
    int trcd, trp, tras, trtp, trc, twr, trfc, trrd_s, trrd_l, tfaw, tccd_l, twtr_s, twtr_l, trtw, cwl;
  } limits_t;

  // Of the last command that judge() has got
  bit [PATHS-1:0] holds;                               // the rows that hold for it
  int             over[PATHS];                         // the distance minus the limit
  int             limit[PATHS], phase[PATHS];          // the limit, and the phase of the first command

  // For the goals of tests, since the simulation began: by row, how often the distance was the limit, one above, two or three above, and
  // further away. And by row, remainder of the limit by 4 and phase of the first command: how often this row alone was at its limit
  int unsigned    near[PATHS][4], alone[PATHS][4][4];

  // By row and bank: the slot of the first command, and the first slot in which the second one may come
  protected int       first[PATHS][8], free[PATHS][8];
  protected bit [7:0] open;
  protected int       acts[$], act_ends[$];            // the last four ACTIVATE commands

  function new();
    clear();
  endfunction

  function void clear();
    foreach (first[p, b]) first[p][b] = -1;
    open = '0; acts.delete(); act_ends.delete();
  endfunction

  protected function void start(path_e path, int bank, int slot, int length);
    if (first[path][bank] >= 0 && free[path][bank] > slot + length) return;
    first[path][bank] = slot; free[path][bank] = slot + length;
  endfunction

  // The second command of `path` stands at `slot`, and `banks` are those whose first commands count
  protected function void look(path_e path, bit [7:0] banks, int slot);
    int best = -1;
    for (int b = 0; b < 8; b++) if (banks[b] && first[path][b] >= 0 && (best < 0 || free[path][b] > free[path][best])) best = b;
    if (best >= 0) found(path, slot, first[path][best], free[path][best]);
  endfunction

  protected function void found(path_e path, int slot, int from, int to);
    holds[path] = 1'b1; over[path] = slot - to; limit[path] = to - from; phase[path] = from % 4;
    if (slot >= to) near[path][slot == to ? 0 : slot == to + 1 ? 1 : slot <= to + 3 ? 2 : 3]++;
  endfunction

  // The only row whose limit the last command has met exactly, or -1
  function int only_exact();
    only_exact = -1;
    for (int p = 0; p < PATHS; p++)
      if (holds[p] && over[p] == 0) begin
        if (only_exact >= 0) return -1;
        only_exact = p;
      end
  endfunction

  function void judge(ddr_pkg::command_e kind, bit [2:0] bank, int slot, limits_t l);
    bit [7:0] itself = 8'h1 << bank, group = bank[2] ? 8'hf0 : 8'h0f, closed;
    holds = '0;
    look(REF_ANY, 8'h01, slot);
    case (kind)
      ddr_pkg::ACTIVATE: begin
        look(ACT_ACT, itself, slot); look(ACT_ACT_L, group & ~itself, slot); look(ACT_ACT_S, ~group, slot); look(PRE_ACT, itself, slot);
        if (acts.size() == 4) begin
          found(FOUR_ACTS, slot, acts[0], act_ends[0]);
          void'(acts.pop_front()); void'(act_ends.pop_front());
        end
        start(ACT_COL, bank, slot, l.trcd); start(ACT_PRE, bank, slot, l.tras); start(ACT_ACT, bank, slot, l.trc); start(ACT_REF, bank, slot, l.trc);
        start(ACT_ACT_L, bank, slot, l.trrd_l); start(ACT_ACT_S, bank, slot, l.trrd_s);
        acts.push_back(slot); act_ends.push_back(slot + l.tfaw);
        open[bank] = 1'b1;
      end
      ddr_pkg::READ: begin
        look(ACT_COL, itself, slot); look(RD_RD_L, group, slot); look(RD_RD_S, ~group, slot); look(WR_RD_L, group, slot); look(WR_RD_S, ~group, slot);
        start(RD_RD_L, bank, slot, l.tccd_l); start(RD_RD_S, bank, slot, 4); start(RD_WR, bank, slot, l.trtw); start(RD_PRE, bank, slot, l.trtp);
      end
      ddr_pkg::WRITE: begin
        look(ACT_COL, itself, slot); look(WR_WR_L, group, slot); look(WR_WR_S, ~group, slot); look(RD_WR, 8'hff, slot);
        start(WR_WR_L, bank, slot, l.tccd_l); start(WR_WR_S, bank, slot, 4); start(WR_PRE, bank, slot, l.cwl + 4 + l.twr);
        start(WR_RD_L, bank, slot, l.cwl + 4 + l.twtr_l); start(WR_RD_S, bank, slot, l.cwl + 4 + l.twtr_s);
      end
      // One of all banks counts as one for each open bank (5.7#22), and as none without an open bank. One of a single bank always counts
      ddr_pkg::PRECHARGE, ddr_pkg::PRECHARGE_ALL: begin
        closed = kind == ddr_pkg::PRECHARGE ? itself : open;
        look(ACT_PRE, closed & open, slot); look(RD_PRE, closed & open, slot); look(WR_PRE, closed & open, slot);
        for (int b = 0; b < 8; b++) if (closed[b]) begin
          start(PRE_ACT, b, slot, l.trp); start(PRE_REF, b, slot, l.trp); start(PRE_MRS, b, slot, l.trp);
          first[ACT_COL][b] = -1; first[ACT_PRE][b] = -1; first[RD_PRE][b] = -1; first[WR_PRE][b] = -1;       // the row is gone
        end
        open &= ~closed;
      end
      ddr_pkg::REFRESH: begin
        look(ACT_REF, 8'hff, slot); look(PRE_REF, 8'hff, slot);
        start(REF_ANY, 0, slot, l.trfc);
      end
      ddr_pkg::MRS, ddr_pkg::ZQCL: look(PRE_MRS, 8'hff, slot);
      default: ;
    endcase
  endfunction
endclass

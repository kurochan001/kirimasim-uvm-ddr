// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
/* The driver of ddr_mc: it starts the DRAM as section 5.3 of the specification says, and hands it to the block.
 *
 * It is plain C that also compiles as C++, without a library, a heap or global data. It reaches the block through the
 * three functions of its platform alone, so the same source runs behind DPI-C in the bench of the block (tb/sw/) and on a
 * CPU at the chip top. All its accesses are those of the register interface: it never touches the DRAM itself.
 */
#ifndef DDR_MC_DRIVER_H
#define DDR_MC_DRIVER_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* The platform --------------------------------------------------------------------------------------------------- */

/* One access with 32 bits, at an offset of rtl/regs/ddr_mc_regs.h. They return 0, or another value when the block has
 * refused the access (PSLVERR, section 4.1) or did not answer it. */
int ddr_mc_read(uint32_t offset, uint32_t *value);
int ddr_mc_write(uint32_t offset, uint32_t value);
/* Returns after at least this many cycles of clk. */
void ddr_mc_wait(uint32_t cycles);

/* Settings --------------------------------------------------------------------------------------------------------- */

enum ddr_mc_speed { DDR_MC_1600 = 0, DDR_MC_2400 = 1 };

struct ddr_mc_settings {
    uint32_t tck_ps;                                /* one DRAM clock. A cycle of clk has four */
    uint32_t reset_ns, cke_ns;                      /* the two long waits, steps 1 and 2. A simulation makes them shorter */
    uint32_t txpr, tmrd, tmod, tzqinit, tdllk;      /* the waits after them, in DRAM clocks */
    uint32_t mode[7];                               /* the values of MR0 to MR6 */
    uint32_t trcd, trp, tras, trtp, trc, twr, trfc, trrd_s, trrd_l, tfaw, tccd_l, twtr_s, twtr_l, trtw, cl, cwl;
    uint32_t trefi, postpone, max_pass, map_mode, map_rows;
};

/* Fills in the settings of section 5.3 for the 8 Gbit DRAM of the specification. What section 5.3 leaves to software,
 * SCHED, MAP and REFRESH.POSTPONE, gets the reset values of the registers. */
int ddr_mc_settings_for(enum ddr_mc_speed speed, struct ddr_mc_settings *settings);

/* Calls. Each returns 0 or an error, which has the kind in its low 8 bits and the offset of the access above them ---- */

enum ddr_mc_error {
    DDR_MC_OK = 0,
    DDR_MC_REFUSED = 1,       /* the block has refused an access */
    DDR_MC_TIMEOUT = 2,       /* STATUS.BUSY stayed 1 */
    DDR_MC_NOT_FOUND = 3,     /* ID is not that of ddr_mc with this major version */
    DDR_MC_WRONG_STATE = 4,   /* the block is enabled or busy, where it has to be idle */
    DDR_MC_BAD_SETTINGS = 5   /* a setting does not fit its field, or no such speed */
};
#define DDR_MC_ERROR_KIND(error) ((error) & 0xff)
#define DDR_MC_ERROR_OFFSET(error) (((error) >> 8) & 0xfff)

/* The start of section 5.3, steps 1 to 7. The block has to be disabled and idle, as after its reset. A DRAM that runs
 * already loses its content. */
int ddr_mc_start(const struct ddr_mc_settings *settings);

/* Turns the block off, and waits until it has ended its work (section 5.1). The DRAM gets no refresh after that. */
int ddr_mc_disable(void);
/* Turns it on again, without a new start of the DRAM. The settings stay as they are. */
int ddr_mc_enable(void);
/* Sends `count` REFRESH commands while the block is disabled, each with the TRFC of `settings`. When software has written another
 * TRFC since the start, `settings` has to have it.
 *
 * The driver has no clock and keeps no account, so the caller says how many REFRESH commands the DRAM needs. To keep the content
 * of the DRAM over a disable (sections 5.8 and 9.2), the caller has to
 * - count the REFRESH commands of the block and those of software together. The block sends one for each interval that has ended while
 *   it is enabled, and pays its whole debt before ddr_mc_disable() returns. STAT_REF counts both kinds;
 * - count the time as it is. The part of an interval that a disable cuts off, the time without the block, and the time that the REFRESH
 *   commands take all count, and none of them as a whole interval. A new enable starts the counter of the block again, but not the
 *   time of the DRAM;
 * - send enough before ddr_mc_enable(): from the last REFRESH to the next one, less than 9 x tREFI may go by, and no more than 8
 *   refreshes may wait. After the enable the first REFRESH of the block can come as late as POSTPONE + 1 intervals and 40 cycles;
 * - not send too many: at most 16 REFRESH commands may come in any 2 x tREFI, and those that the block has sent at the disable count,
 *   too. So a short time with the block must not be paid with a whole REFRESH each time. */
int ddr_mc_refresh(const struct ddr_mc_settings *settings, uint32_t count);

#ifdef __cplusplus
}
#endif

#endif /* DDR_MC_DRIVER_H */

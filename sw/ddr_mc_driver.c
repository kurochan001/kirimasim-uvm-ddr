/* Copyright (c) 2026 The kirimasim-uvm-ddr Authors
 * SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
 *
 * The driver of ddr_mc. The numbers in the comments are the sections of the specification.
 */
#include "ddr_mc_driver.h"

#include "../rtl/regs/ddr_mc_regs.h"

#define DDR_MC_DEVICE 0xdd40u
#define DDR_MC_MAJOR 1u

/* The code of SW_CMD.OP (4.2) */
enum operation { OP_MRS = 0, OP_REFRESH = 1, OP_PRECHARGE = 2, OP_ZQCL = 3 };

/* A pin of PINS changes in the second cycle after the write at the latest (5.2). One more, so that no rounding of the
 * platform matters. */
#define PIN_DELAY 3u
/* The command comes up to 4 cycles after its write, and STATUS.BUSY falls up to 4 cycles after the wait (5.1, 5.2). */
#define COMMAND_DELAY 8u
/* So many looks at STATUS, 16 cycles from each other, before a disabled block counts as stuck */
#define IDLE_LOOKS 4096u

static int failed(enum ddr_mc_error kind, uint32_t offset)
{
    return (int)kind | (int)(offset << 8);
}

static int write_register(uint32_t offset, uint32_t value)
{
    return ddr_mc_write(offset, value) ? failed(DDR_MC_REFUSED, offset) : DDR_MC_OK;
}

static int read_register(uint32_t offset, uint32_t *value)
{
    return ddr_mc_read(offset, value) ? failed(DDR_MC_REFUSED, offset) : DDR_MC_OK;
}

/* Waits until STATUS.BUSY is 0. */
static int wait_idle(uint32_t looks)
{
    uint32_t status = 0;
    int error;

    while (looks-- != 0u) {
        error = read_register(DDR_MC_STATUS_OFFSET, &status);
        if (error)
            return error;
        if ((status & DDR_MC_STATUS_BUSY_MASK) == 0u)
            return DDR_MC_OK;
        ddr_mc_wait(16u);
    }
    return failed(DDR_MC_TIMEOUT, DDR_MC_STATUS_OFFSET);
}

static uint32_t cycles_of_clocks(uint32_t clocks)
{
    return (clocks + 3u) / 4u;
}

/* Rounded up. The longest wait of 5.3, 500 us, is far below the limit of 32 bits here. */
static uint32_t cycles_of_ns(uint32_t ns, uint32_t tck_ps)
{
    uint32_t cycle_ps = 4u * tck_ps, whole = ns / cycle_ps, rest = ns % cycle_ps;

    return whole * 1000u + (rest * 1000u + cycle_ps - 1u) / cycle_ps;
}

/* One command of software, and then at least `clocks` DRAM clocks until the next one may come: 4 x (WAIT + 1) >= N (5.2).
 * `address` has the 14 low address bits, `bank` the bank address in its bits 1 and 0 and the bank group in bit 2. */
static int command(enum operation op, uint32_t bank, uint32_t address, uint32_t clocks)
{
    uint32_t cycles = cycles_of_clocks(clocks), wait = cycles > 0u ? cycles - 1u : 0u, value;
    int error;

    if (wait > (DDR_MC_SW_CMD_WAIT_MASK >> DDR_MC_SW_CMD_WAIT_SHIFT) || address > DDR_MC_SW_CMD_A_MASK || bank > 7u)
        return failed(DDR_MC_BAD_SETTINGS, DDR_MC_SW_CMD_OFFSET);
    value = (address << DDR_MC_SW_CMD_A_SHIFT) | ((bank & 3u) << DDR_MC_SW_CMD_BA_SHIFT) | ((bank >> 2) << DDR_MC_SW_CMD_BG_SHIFT)
        | ((uint32_t)op << DDR_MC_SW_CMD_OP_SHIFT) | (wait << DDR_MC_SW_CMD_WAIT_SHIFT);
    error = write_register(DDR_MC_SW_CMD_OFFSET, value);
    if (error)
        return error;
    ddr_mc_wait(wait + COMMAND_DELAY);
    return wait_idle(IDLE_LOOKS);
}

static int mode_register(const struct ddr_mc_settings *settings, uint32_t number, uint32_t clocks)
{
    return command(OP_MRS, number, settings->mode[number], clocks);
}

/* The two speeds of 5.3 ------------------------------------------------------------------------------------------- */

int ddr_mc_settings_for(enum ddr_mc_speed speed, struct ddr_mc_settings *s)
{
    uint32_t n;

    if (speed != DDR_MC_1600 && speed != DDR_MC_2400)
        return failed(DDR_MC_BAD_SETTINGS, 0u);

    s->reset_ns = 200000u;
    s->cke_ns = 500000u;
    s->tmrd = 8u;
    s->tmod = 24u;
    s->tzqinit = 1024u;
    for (n = 0u; n < 7u; n++)
        s->mode[n] = 0u;
    s->mode[1] = 0x0001u;      /* the DLL on */
    s->mode[5] = 0x0400u;      /* the data mask on */
    if (speed == DDR_MC_1600) {
        s->tck_ps = 1250u;
        s->txpr = 288u;    s->tdllk = 597u;
        s->mode[0] = 0x0310u;  s->mode[2] = 0x0000u;  s->mode[6] = 0x0400u;
        s->trcd = 11u;     s->trp = 11u;     s->tras = 28u;    s->trtp = 6u;
        s->trc = 39u;      s->twr = 12u;     s->trfc = 280u;
        s->trrd_s = 5u;    s->trrd_l = 6u;   s->tfaw = 28u;    s->tccd_l = 5u;
        s->twtr_s = 2u;    s->twtr_l = 6u;   s->trtw = 8u;
        s->cl = 11u;       s->cwl = 9u;      s->trefi = 1560u;
    } else {
        s->tck_ps = 833u;
        s->txpr = 433u;    s->tdllk = 768u;
        s->mode[0] = 0x0964u;  s->mode[2] = 0x0018u;  s->mode[6] = 0x0800u;
        s->trcd = 17u;     s->trp = 17u;     s->tras = 39u;    s->trtp = 9u;
        s->trc = 56u;      s->twr = 18u;     s->trfc = 421u;
        s->trrd_s = 7u;    s->trrd_l = 8u;   s->tfaw = 36u;    s->tccd_l = 6u;
        s->twtr_s = 3u;    s->twtr_l = 9u;   s->trtw = 11u;
        s->cl = 17u;       s->cwl = 12u;     s->trefi = 2340u;
    }
    s->postpone = (DDR_MC_REFRESH_RESET & DDR_MC_REFRESH_POSTPONE_MASK) >> DDR_MC_REFRESH_POSTPONE_SHIFT;
    s->max_pass = (DDR_MC_SCHED_RESET & DDR_MC_SCHED_MAX_PASS_MASK) >> DDR_MC_SCHED_MAX_PASS_SHIFT;
    s->map_mode = (DDR_MC_MAP_RESET & DDR_MC_MAP_MODE_MASK) >> DDR_MC_MAP_MODE_SHIFT;
    s->map_rows = (DDR_MC_MAP_RESET & DDR_MC_MAP_ROWS_MASK) >> DDR_MC_MAP_ROWS_SHIFT;
    return DDR_MC_OK;
}

/* A value that does not fit its field would change the field above it, so it is an error. The limits inside the fields
 * are those of the block, which refuses the write. */
static uint32_t place(uint32_t value, uint32_t shift, uint32_t mask, uint32_t *lost)
{
    if (value > (mask >> shift))
        *lost = 1u;
    return (value << shift) & mask;
}

#define PLACE(value, field) place((value), field##_SHIFT, field##_MASK, &lost)

/* Step 7 without the enable */
static int write_settings(const struct ddr_mc_settings *s)
{
    uint32_t offsets[8], values[8], lost = 0u, n;
    int error;

    offsets[0] = DDR_MC_TIM0_OFFSET;
    values[0] = PLACE(s->trcd, DDR_MC_TIM0_TRCD) | PLACE(s->trp, DDR_MC_TIM0_TRP) | PLACE(s->tras, DDR_MC_TIM0_TRAS) | PLACE(s->trtp, DDR_MC_TIM0_TRTP);
    offsets[1] = DDR_MC_TIM1_OFFSET;
    values[1] = PLACE(s->trc, DDR_MC_TIM1_TRC) | PLACE(s->twr, DDR_MC_TIM1_TWR) | PLACE(s->trfc, DDR_MC_TIM1_TRFC);
    offsets[2] = DDR_MC_TIM2_OFFSET;
    values[2] = PLACE(s->trrd_s, DDR_MC_TIM2_TRRD_S) | PLACE(s->trrd_l, DDR_MC_TIM2_TRRD_L) | PLACE(s->tfaw, DDR_MC_TIM2_TFAW) | PLACE(s->tccd_l, DDR_MC_TIM2_TCCD_L);
    offsets[3] = DDR_MC_TIM3_OFFSET;
    values[3] = PLACE(s->twtr_s, DDR_MC_TIM3_TWTR_S) | PLACE(s->twtr_l, DDR_MC_TIM3_TWTR_L) | PLACE(s->trtw, DDR_MC_TIM3_TRTW);
    offsets[4] = DDR_MC_LAT_OFFSET;
    values[4] = PLACE(s->cl, DDR_MC_LAT_CL) | PLACE(s->cwl, DDR_MC_LAT_CWL);
    offsets[5] = DDR_MC_SCHED_OFFSET;
    values[5] = PLACE(s->max_pass, DDR_MC_SCHED_MAX_PASS);
    offsets[6] = DDR_MC_MAP_OFFSET;
    values[6] = PLACE(s->map_mode, DDR_MC_MAP_MODE) | PLACE(s->map_rows, DDR_MC_MAP_ROWS);
    offsets[7] = DDR_MC_REFRESH_OFFSET;
    values[7] = PLACE(s->trefi, DDR_MC_REFRESH_TREFI) | PLACE(s->postpone, DDR_MC_REFRESH_POSTPONE);
    if (lost)
        return failed(DDR_MC_BAD_SETTINGS, 0u);
    for (n = 0u; n < 8u; n++) {
        error = write_register(offsets[n], values[n]);
        if (error)
            return error;
    }
    return DDR_MC_OK;
}

/* Calls ------------------------------------------------------------------------------------------------------------- */

int ddr_mc_start(const struct ddr_mc_settings *s)
{
    static const uint8_t order[6] = {3u, 6u, 5u, 4u, 2u, 1u};      /* step 4. MR0 comes last, as step 5 */
    uint32_t value = 0u, clocks, n;
    int error;

    error = read_register(DDR_MC_ID_OFFSET, &value);
    if (error)
        return error;
    if ((value & (DDR_MC_ID_DEVICE_MASK | DDR_MC_ID_MAJOR_MASK)) != ((DDR_MC_DEVICE << DDR_MC_ID_DEVICE_SHIFT) | (DDR_MC_MAJOR << DDR_MC_ID_MAJOR_SHIFT)))
        return failed(DDR_MC_NOT_FOUND, DDR_MC_ID_OFFSET);
    error = read_register(DDR_MC_CTRL_OFFSET, &value);
    if (error)
        return error;
    if (value & DDR_MC_CTRL_ENABLE_MASK)
        return failed(DDR_MC_WRONG_STATE, DDR_MC_CTRL_OFFSET);
    error = read_register(DDR_MC_STATUS_OFFSET, &value);
    if (error)
        return error;
    if (value & DDR_MC_STATUS_BUSY_MASK)
        return failed(DDR_MC_WRONG_STATE, DDR_MC_STATUS_OFFSET);

    /* Step 1. Both pins are 0 after a reset of the block. A DRAM that ran before is held in reset here. */
    error = write_register(DDR_MC_PINS_OFFSET, 0u);
    if (error)
        return error;
    ddr_mc_wait(cycles_of_ns(s->reset_ns, s->tck_ps) + PIN_DELAY);

    /* Step 2 */
    error = write_register(DDR_MC_PINS_OFFSET, DDR_MC_PINS_RESET_N_MASK);
    if (error)
        return error;
    ddr_mc_wait(cycles_of_ns(s->cke_ns, s->tck_ps) + PIN_DELAY);

    /* Step 3 */
    error = write_register(DDR_MC_PINS_OFFSET, DDR_MC_PINS_RESET_N_MASK | DDR_MC_PINS_CKE_MASK);
    if (error)
        return error;
    ddr_mc_wait(cycles_of_clocks(s->txpr) + PIN_DELAY);

    /* Steps 4 and 5. The command after MR1 is an MRS too, so TMRD is enough there. */
    for (n = 0u; n < 6u; n++) {
        error = mode_register(s, order[n], s->tmrd);
        if (error)
            return error;
    }
    error = mode_register(s, 0u, s->tmod);
    if (error)
        return error;

    /* Step 6. The DLL has had TMOD of its time when ZQCL goes out. */
    clocks = s->tzqinit;
    if (s->tdllk > s->tmod && s->tdllk - s->tmod > clocks)
        clocks = s->tdllk - s->tmod;
    error = command(OP_ZQCL, 0u, 1u << 10, clocks);
    if (error)
        return error;

    /* Step 7 */
    error = write_settings(s);
    if (error)
        return error;
    return ddr_mc_enable();
}

int ddr_mc_enable(void)
{
    return write_register(DDR_MC_CTRL_OFFSET, DDR_MC_CTRL_ENABLE_MASK);
}

int ddr_mc_disable(void)
{
    int error = write_register(DDR_MC_CTRL_OFFSET, 0u);

    return error ? error : wait_idle(IDLE_LOOKS);
}

int ddr_mc_refresh(const struct ddr_mc_settings *s, uint32_t count)
{
    int error = DDR_MC_OK;

    while (count-- != 0u && !error)
        error = command(OP_REFRESH, 0u, 0u, s->trfc);
    return error;
}

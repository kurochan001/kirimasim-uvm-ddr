/* Copyright (c) 2026 The kirimasim-uvm-ddr Authors
 * SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
 *
 * The driver of sw/ on the host, against a small picture of the registers that counts cycles. It compares every access with
 * section 5.3 of the specification, whose numbers stand here once more, and the waits between the events at the pins. It
 * also shows that the driver is plain C99: the bench compiles it as C++.
 */
#include <stdio.h>
#include <string.h>

#include "../../../sw/ddr_mc_driver.h"

#define MOST 64

struct access { uint32_t offset, value; unsigned long cycle; };

static struct access writes[MOST];
static unsigned count, checks, faults, refuse_write;    /* refuse_write: the number of the write to refuse, from 1 on */
static unsigned long now, busy_until;
static uint32_t id;

static void check(int good, const char *what, unsigned long got, unsigned long want)
{
    checks++;
    if (good)
        return;
    faults++;
    printf("error: %s: %lu, expected %lu\n", what, got, want);
}

static void check_equal(const char *what, unsigned long got, unsigned long want) { check(got == want, what, got, want); }
static void check_least(const char *what, unsigned long got, unsigned long want) { check(got >= want, what, got, want); }

int ddr_mc_read(uint32_t offset, uint32_t *value)
{
    now += 2;
    *value = offset == 0x000 ? id : offset == 0x008 ? (uint32_t)(now < busy_until) : 0u;
    return 0;
}

int ddr_mc_write(uint32_t offset, uint32_t value)
{
    now += 2;
    if (count < MOST) {
        writes[count].offset = offset; writes[count].value = value; writes[count].cycle = now;
    }
    count++;
    if (count == refuse_write)
        return 1;
    if (offset == 0x010)
        busy_until = now + 1 + (value >> 20) + 1;      /* the command comes at once, the least that the block may take */
    return 0;
}

void ddr_mc_wait(uint32_t cycles) { now += cycles; }

static void restart(void)
{
    count = 0; now = 0; busy_until = 0; refuse_write = 0; id = 0xdd400100u;
}

/* A pin changes up to two cycles after its write, and a command comes one cycle after it at the earliest. So one cycle of a
 * distance between two writes may be lost at the pins. */
static unsigned long clocks_between(unsigned from, unsigned to) { return 4 * (writes[to].cycle - writes[from].cycle - 1); }

static void start(enum ddr_mc_speed speed, int in_full)
{
    static const uint32_t order[7] = {3, 6, 5, 4, 2, 1, 0};
    static const uint32_t modes[2][7] = {{0x0310, 1, 0x0000, 0, 0, 0x0400, 0x0400}, {0x0964, 1, 0x0018, 0, 0, 0x0400, 0x0800}};
    static const uint32_t settings[2][8][2] = {
        {{0x020, 0x061c0b0b}, {0x024, 0x01180c27}, {0x028, 0x00051c65}, {0x02c, 0x00000862}, {0x030, 0x0000090b}, {0x014, 0x10}, {0x018, 0x21}, {0x01c, 0x00070618}},
        {{0x020, 0x09271111}, {0x024, 0x01a51238}, {0x028, 0x00062487}, {0x02c, 0x00000b93}, {0x030, 0x00000c11}, {0x014, 0x10}, {0x018, 0x21}, {0x01c, 0x00070924}}};
    static const unsigned long txpr[2] = {288, 433}, tdllk[2] = {597, 768}, tck_ps[2] = {1250, 833};
    struct ddr_mc_settings s;
    unsigned n;

    restart();
    check_equal("settings", (unsigned long)ddr_mc_settings_for(speed, &s), 0);
    if (!in_full)
        s.reset_ns = s.cke_ns = 1000;
    check_equal("start", (unsigned long)ddr_mc_start(&s), 0);
    check_equal("number of writes", count, 20);
    for (n = 0; n < 3; n++) {
        check_equal("offset of PINS", writes[n].offset, 0x00c);
        check_equal("value of PINS", writes[n].value, n == 0 ? 0 : n == 1 ? 1 : 3);
    }
    check_least("ps with RESET_N at 0", clocks_between(0, 1) * tck_ps[speed], in_full ? 200000000ul : 1000000ul);
    check_least("ps with CKE at 0", clocks_between(1, 2) * tck_ps[speed], in_full ? 500000000ul : 1000000ul);
    check_least("TXPR", clocks_between(2, 3), txpr[speed]);
    for (n = 0; n < 7; n++) {
        uint32_t value = writes[3 + n].value;
        check_equal("offset of SW_CMD", writes[3 + n].offset, 0x010);
        check_equal("command without its WAIT", value & 0xfffff, modes[speed][order[n]] | (order[n] & 3) << 14 | (order[n] >> 2) << 16);
        check_least("4 x (WAIT + 1) after MRS", 4 * ((value >> 20) + 1), n < 6 ? 8 : 24);
    }
    check_equal("ZQCL", writes[10].offset == 0x010 ? writes[10].value & 0xfffff : 0, 0x60400);
    check_least("4 x (WAIT + 1) after ZQCL", 4 * ((writes[10].value >> 20) + 1), 1024);
    check_least("TDLLK", 4 * (writes[19].cycle - writes[9].cycle - 4), tdllk[speed]);
    for (n = 0; n < 8; n++) {
        check_equal("offset of a setting", writes[11 + n].offset, settings[speed][n][0]);
        check_equal("value of a setting", writes[11 + n].value, settings[speed][n][1]);
    }
    check_equal("offset of the last write", writes[19].offset, 0x004);
    check_equal("CTRL", writes[19].value, 1);
}

int main(void)
{
    struct ddr_mc_settings s;
    unsigned n;
    int speed, error;

    for (speed = 0; speed < 2; speed++) {
        start((enum ddr_mc_speed)speed, 0);
        start((enum ddr_mc_speed)speed, 1);
    }

    /* Each refused write ends the start, with its offset */
    for (n = 1; n <= 20; n++) {
        restart();
        (void)ddr_mc_settings_for(DDR_MC_1600, &s);
        refuse_write = n;
        error = ddr_mc_start(&s);
        check_equal("kind of the error", (unsigned long)DDR_MC_ERROR_KIND(error), DDR_MC_REFUSED);
        check_equal("offset of the error", (unsigned long)DDR_MC_ERROR_OFFSET(error), writes[n - 1].offset);
        check_equal("writes up to the refused one", count, n);
    }

    restart(); id = 0xdd400200u;
    check_equal("another major version", (unsigned long)DDR_MC_ERROR_KIND(ddr_mc_start(&s)), DDR_MC_NOT_FOUND);
    restart(); busy_until = ~0ul;
    check_equal("start of a busy block", (unsigned long)DDR_MC_ERROR_KIND(ddr_mc_start(&s)), DDR_MC_WRONG_STATE);
    check_equal("disable of a stuck block", (unsigned long)DDR_MC_ERROR_KIND(ddr_mc_disable()), DDR_MC_TIMEOUT);
    restart(); s.trcd = 32;
    check_equal("a value too large for its field", (unsigned long)DDR_MC_ERROR_KIND(ddr_mc_start(&s)), DDR_MC_BAD_SETTINGS);

    restart();
    (void)ddr_mc_settings_for(DDR_MC_2400, &s);
    check_equal("refresh", (unsigned long)ddr_mc_refresh(&s, 3), 0);
    check_equal("number of REFRESH", count, 3);
    for (n = 0; n < 3; n++)
        check_equal("REFRESH", writes[n].value, 0x20000u | 105u << 20);

    printf("CHECKS %u\n", checks);
    return faults != 0;
}

// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
/* The platform of sw/ddr_mc_driver.c in the bench of the block. Its three functions call the tasks that ddr_mc_sw_pkg
 * exports, so each register access is a transfer on APB that takes its time. The calls of the driver come from there too.
 */
#include "../../sw/ddr_mc_driver.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Exported by ddr_mc_sw_pkg. A task returns 1 when it was disabled, which the bench never does. */
int ddr_sw_reg_read(uint32_t offset, uint32_t *value, int *failed);
int ddr_sw_reg_write(uint32_t offset, uint32_t value, int *failed);
int ddr_sw_wait(uint32_t cycles);

int ddr_mc_read(uint32_t offset, uint32_t *value)
{
    int failed = 1;
    return ddr_sw_reg_read(offset, value, &failed) || failed;
}

int ddr_mc_write(uint32_t offset, uint32_t value)
{
    int failed = 1;
    return ddr_sw_reg_write(offset, value, &failed) || failed;
}

void ddr_mc_wait(uint32_t cycles)
{
    (void)ddr_sw_wait(cycles);
}

/* What a test may change of the settings of section 5.3. A negative value keeps the one of the driver. */
static int chosen(int speed, int power_up_ns, int map_mode, int map_rows, int max_pass, int postpone, int trefi, struct ddr_mc_settings *settings)
{
    int error = ddr_mc_settings_for((enum ddr_mc_speed)speed, settings);
    if (error)
        return error;
    if (power_up_ns >= 0)
        settings->reset_ns = settings->cke_ns = (uint32_t)power_up_ns;
    if (map_mode >= 0)
        settings->map_mode = (uint32_t)map_mode;
    if (map_rows >= 0)
        settings->map_rows = (uint32_t)map_rows;
    if (max_pass >= 0)
        settings->max_pass = (uint32_t)max_pass;
    if (postpone >= 0)
        settings->postpone = (uint32_t)postpone;
    if (trefi >= 0)
        settings->trefi = (uint32_t)trefi;
    return DDR_MC_OK;
}

int ddr_sw_start(int speed, int power_up_ns, int map_mode, int map_rows, int max_pass, int postpone, int trefi, int *error)
{
    struct ddr_mc_settings settings;
    *error = chosen(speed, power_up_ns, map_mode, map_rows, max_pass, postpone, trefi, &settings);
    if (!*error)
        *error = ddr_mc_start(&settings);
    return 0;
}

int ddr_sw_enable(int *error)
{
    *error = ddr_mc_enable();
    return 0;
}

int ddr_sw_disable(int *error)
{
    *error = ddr_mc_disable();
    return 0;
}

int ddr_sw_refresh(int speed, int trfc, int count, int *error)
{
    struct ddr_mc_settings settings;
    *error = ddr_mc_settings_for((enum ddr_mc_speed)speed, &settings);
    if (trfc >= 0)
        settings.trfc = (uint32_t)trfc;
    if (!*error)
        *error = ddr_mc_refresh(&settings, (uint32_t)count);
    return 0;
}

#ifdef __cplusplus
}
#endif

// SPDX-License-Identifier: GPL-2.0
/*
 * tb330xu_spmdeps - minimal no-op stubs for the 8 debug/idle/thermal-timer
 * symbols imported by MTK_INTERNAL_SPM.ko so SPM firmware can initialize
 * and grant MD1 hardware resource requests (MD1SRC_ACK / DDREN) on TB330XU.
 */
#include <linux/module.h>

unsigned int _golden_read_reg(unsigned int addr) { return 0; }
EXPORT_SYMBOL(_golden_read_reg);

void mt_power_gs_t_dump_suspend(int count, ...) {}
EXPORT_SYMBOL(mt_power_gs_t_dump_suspend);

void mt_power_gs_t_dump_dpidle(int count, ...) {}
EXPORT_SYMBOL(mt_power_gs_t_dump_dpidle);

void mt_power_gs_t_dump_sodi3(int count, ...) {}
EXPORT_SYMBOL(mt_power_gs_t_dump_sodi3);

int mtk_enter_idle_state(int idx) { return 0; }
EXPORT_SYMBOL(mtk_enter_idle_state);

int mtkTTimer_start_timer(void) { return 0; }
EXPORT_SYMBOL(mtkTTimer_start_timer);

int mtkTTimer_cancel_timer(void) { return 0; }
EXPORT_SYMBOL(mtkTTimer_cancel_timer);

static int __init spmdeps_init(void)
{
	pr_info("tb330xu_spmdeps: loaded 8 no-op stubs for MTK_INTERNAL_SPM\n");
	return 0;
}

static void __exit spmdeps_exit(void) {}

module_init(spmdeps_init);
module_exit(spmdeps_exit);
MODULE_DESCRIPTION("TB330XU no-op debug/idle stubs for MTK_INTERNAL_SPM");
MODULE_LICENSE("GPL");

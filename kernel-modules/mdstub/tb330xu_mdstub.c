// SPDX-License-Identifier: GPL-2.0
/*
 * tb330xu_mdstub - no-op stand-ins for the 5 vendor symbols imported by
 * ccci_md_all.ko on Lenovo Tab M11 LTE (TB330XU / MT6768) from modules we do
 * not load (MediaTek display RF-hopping callbacks, DEVAPC/SMPU violation
 * callbacks; ufs_mtk_cali_hold/release are already provided by ufs-mediatek-dbg.ko).
 */
#include <linux/module.h>

int mtk_disp_mipi_ccci_callback(unsigned int en, unsigned int usrdata)
{
	return 0;
}
EXPORT_SYMBOL(mtk_disp_mipi_ccci_callback);

int mtk_disp_osc_ccci_callback(unsigned int en, unsigned int usrdata)
{
	return 0;
}
EXPORT_SYMBOL(mtk_disp_osc_ccci_callback);

int smpu_clear_md_violation(void)
{
	return 0;
}
EXPORT_SYMBOL(smpu_clear_md_violation);

void register_devapc_vio_callback(void *cb)
{
}
EXPORT_SYMBOL(register_devapc_vio_callback);

int mtk_smpu_md_handling_register(void *cb)
{
	return 0;
}
EXPORT_SYMBOL(mtk_smpu_md_handling_register);

void mtk_emidbg_dump(void)
{
}
EXPORT_SYMBOL(mtk_emidbg_dump);

static int __init mdstub_init(void)
{
	pr_info("tb330xu_mdstub: loaded 7 no-op stubs for ccci_md_all\n");
	return 0;
}

static void __exit mdstub_exit(void)
{
}

module_init(mdstub_init);
module_exit(mdstub_exit);
MODULE_DESCRIPTION("TB330XU LTE modem (ccci_md_all) vendor symbol stubs");
MODULE_LICENSE("GPL");

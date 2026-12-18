// SPDX-License-Identifier: GPL-2.0
/*
 * tb330fu_spmstub (TB330XU LTE edition)
 *
 * Stands in for:
 *   1. Three MTK_INTERNAL_SPM.ko functions imported by snd-soc-mt6768-afe.ko
 *      (spm_resource_req, mtk_idle_notifier_register, RegisterConditionEnterSuspend)
 *   2. Two ccci_md_all.ko modem shared-memory functions imported by TB330XU LTE's
 *      snd-soc-mtk-common.ko (get_md_resv_mem_info, get_smem_phy_start_addr)
 *
 * All 5 exported CRCs are patched with scripts/patch-crc.py against the target
 * vendor_dlkm audio modules (snd-soc-mt6768-afe.ko and snd-soc-mtk-common.ko).
 */
#include <linux/module.h>
#include <linux/types.h>

int spm_resource_req(unsigned int user, unsigned int req_mask)
{
	return 0;
}
EXPORT_SYMBOL(spm_resource_req);

int mtk_idle_notifier_register(void *notifier)
{
	return 0;
}
EXPORT_SYMBOL(mtk_idle_notifier_register);

int RegisterConditionEnterSuspend(void *cb)
{
	return 0;
}
EXPORT_SYMBOL(RegisterConditionEnterSuspend);

int get_md_resv_mem_info(int md_id, phys_addr_t *r_rw_base, unsigned int *r_rw_size,
			 phys_addr_t *srw_base, unsigned int *srw_size)
{
	return -1;
}
EXPORT_SYMBOL(get_md_resv_mem_info);

phys_addr_t get_smem_phy_start_addr(int md_id, int user_id, int *size_o)
{
	if (size_o)
		*size_o = 0;
	return 0;
}
EXPORT_SYMBOL(get_smem_phy_start_addr);

static int __init spmstub_init(void)
{
	pr_info("tb330fu_spmstub: MTK_INTERNAL_SPM + TB330XU modem-audio no-op stubs loaded\n");
	return 0;
}

static void __exit spmstub_exit(void)
{
}

module_init(spmstub_init);
module_exit(spmstub_exit);
MODULE_DESCRIPTION("no-op stand-ins for MTK_INTERNAL_SPM and modem audio exports on TB330XU");
MODULE_LICENSE("GPL");

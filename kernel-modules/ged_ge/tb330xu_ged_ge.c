// SPDX-License-Identifier: GPL-2.0
/*
 * tb330xu_ged_ge.c — Minimal, GPU-independent /proc/ged shim for MediaTek
 * Graphic Extension (ged_ge) metadata fds used by gralloc/allocator-V2 and
 * camerahalserver on MT6768 (Lenovo Tab M11 TB330XU / TB330FU).
 *
 * Implements only in-memory anonymous-inode metadata regions (GE_ALLOC,
 * GE_GET, GE_SET, GE_INFO) without touching Mali GPU power/DVFS or panfrost.
 */

#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/init.h>
#include <linux/proc_fs.h>
#include <linux/uaccess.h>
#include <linux/slab.h>
#include <linux/mm.h>
#include <linux/mutex.h>
#include <linux/file.h>
#include <linux/fs.h>
#include <linux/anon_inodes.h>
#include <linux/atomic.h>
#include <linux/ioctl.h>

#define GED_BRIDGE_COMMAND_GE_ALLOC  0x64
#define GED_BRIDGE_COMMAND_GE_GET    0x65
#define GED_BRIDGE_COMMAND_GE_SET    0x66
#define GED_BRIDGE_COMMAND_GE_INFO   0x69

#define GED_OK                       0
#define GED_ERROR_FAIL               1
#define GED_ERROR_INVALID_PARAMS     3
#define GED_ERROR_OOM                2

#define GED_GE_MAX_REGIONS           256
#define GED_GE_MAX_TOTAL_BYTES       (4 * 1024 * 1024)

struct ged_bridge_package {
	u32 func_id;
	s32 size;
	void __user *param_in;
	s32 in_size;
	u32 pad1;
	void __user *param_out;
	s32 out_size;
	u32 pad2;
};

struct ged_ge_alloc_out {
	s32 ge_hnd;
	s32 err;
};

struct ged_ge_rw_hdr {
	s32 ge_fd;
	s32 region_id;
	s32 u32_offset;
	s32 u32_size;
};

struct ged_ge_info_out {
	u64 unique_id;
	s32 err;
	s32 pad;
};

struct ged_ge_obj {
	u64 unique_id;
	u32 region_num;
	u32 *region_sizes;
	u32 *region_offsets;
	u8 *data;
	struct mutex lock;
};

static atomic64_t g_ge_uid = ATOMIC64_INIT(0);
static struct proc_dir_entry *g_ged_proc;

static int ged_ge_release(struct inode *inode, struct file *file)
{
	struct ged_ge_obj *obj = file->private_data;

	if (obj) {
		kvfree(obj->data);
		kfree(obj->region_sizes);
		kfree(obj->region_offsets);
		kfree(obj);
	}
	return 0;
}

static const struct file_operations ged_ge_fops = {
	.release = ged_ge_release,
};

static long handle_ge_alloc(struct ged_bridge_package *pkg)
{
	struct ged_ge_alloc_out out = { .ge_hnd = -1, .err = GED_ERROR_FAIL };
	struct ged_ge_obj *obj = NULL;
	s32 region_num = 0;
	u32 total = 0;
	u32 i;
	int fd;

	if (!pkg->param_in || pkg->in_size < 4 || !pkg->param_out || pkg->out_size < 8)
		return -EINVAL;

	if (copy_from_user(&region_num, pkg->param_in, sizeof(region_num)))
		return -EFAULT;

	if (region_num < 0 || region_num > GED_GE_MAX_REGIONS ||
	    pkg->in_size < 4 + region_num * 4) {
		out.err = GED_ERROR_INVALID_PARAMS;
		goto out_copy;
	}

	obj = kzalloc(sizeof(*obj), GFP_KERNEL);
	if (!obj) {
		out.err = GED_ERROR_OOM;
		goto out_copy;
	}
	mutex_init(&obj->lock);
	obj->unique_id = atomic64_inc_return(&g_ge_uid);
	obj->region_num = region_num;

	if (region_num > 0) {
		obj->region_sizes = kcalloc(region_num, sizeof(u32), GFP_KERNEL);
		obj->region_offsets = kcalloc(region_num, sizeof(u32), GFP_KERNEL);
		if (!obj->region_sizes || !obj->region_offsets) {
			out.err = GED_ERROR_OOM;
			goto err_free;
		}
		if (copy_from_user(obj->region_sizes,
				   (u8 __user *)pkg->param_in + 4,
				   region_num * sizeof(u32))) {
			goto err_fault;
		}
		for (i = 0; i < (u32)region_num; i++) {
			u32 sz = ALIGN(obj->region_sizes[i], 4);
			if (sz > GED_GE_MAX_TOTAL_BYTES || total > GED_GE_MAX_TOTAL_BYTES - sz) {
				out.err = GED_ERROR_INVALID_PARAMS;
				goto err_free;
			}
			obj->region_sizes[i] = sz;
			obj->region_offsets[i] = total;
			total += sz;
		}
		if (total > 0) {
			obj->data = kvzalloc(total, GFP_KERNEL);
			if (!obj->data) {
				out.err = GED_ERROR_OOM;
				goto err_free;
			}
		}
	}

	fd = anon_inode_getfd("ged_ge", &ged_ge_fops, obj, O_RDWR | O_CLOEXEC);
	if (fd < 0) {
		out.err = GED_ERROR_FAIL;
		goto err_free;
	}

	out.ge_hnd = fd;
	out.err = GED_OK;
	goto out_copy;

err_fault:
	kvfree(obj->data);
	kfree(obj->region_sizes);
	kfree(obj->region_offsets);
	kfree(obj);
	return -EFAULT;

err_free:
	kvfree(obj->data);
	kfree(obj->region_sizes);
	kfree(obj->region_offsets);
	kfree(obj);

out_copy:
	if (copy_to_user(pkg->param_out, &out, sizeof(out)))
		return -EFAULT;
	return 0;
}

static long handle_ge_get(struct ged_bridge_package *pkg)
{
	struct ged_ge_rw_hdr hdr;
	struct ged_ge_obj *obj;
	struct fd f;
	s32 err = GED_OK;
	u64 off_b, len_b;

	if (!pkg->param_in || pkg->in_size < (s32)sizeof(hdr) ||
	    !pkg->param_out || pkg->out_size < 4)
		return -EINVAL;

	if (copy_from_user(&hdr, pkg->param_in, sizeof(hdr)))
		return -EFAULT;

	f = fdget(hdr.ge_fd);
	if (!f.file || f.file->f_op != &ged_ge_fops) {
		err = GED_ERROR_INVALID_PARAMS;
		goto out_put;
	}
	obj = f.file->private_data;

	if (hdr.region_id < 0 || (u32)hdr.region_id >= obj->region_num ||
	    hdr.u32_offset < 0 || hdr.u32_size < 0) {
		err = GED_ERROR_INVALID_PARAMS;
		goto out_put;
	}

	off_b = (u64)hdr.u32_offset * 4;
	len_b = (u64)hdr.u32_size * 4;
	if (off_b + len_b > obj->region_sizes[hdr.region_id] ||
	    4 + len_b > (u64)pkg->out_size) {
		err = GED_ERROR_INVALID_PARAMS;
		goto out_put;
	}

	if (len_b > 0) {
		mutex_lock(&obj->lock);
		if (copy_to_user((u8 __user *)pkg->param_out + 4,
				 obj->data + obj->region_offsets[hdr.region_id] + off_b,
				 len_b)) {
			mutex_unlock(&obj->lock);
			fdput(f);
			return -EFAULT;
		}
		mutex_unlock(&obj->lock);
	}

out_put:
	fdput(f);
	if (copy_to_user(pkg->param_out, &err, sizeof(err)))
		return -EFAULT;
	return 0;
}

static long handle_ge_set(struct ged_bridge_package *pkg)
{
	struct ged_ge_rw_hdr hdr;
	struct ged_ge_obj *obj;
	struct fd f;
	s32 err = GED_OK;
	u64 off_b, len_b;

	if (!pkg->param_in || pkg->in_size < (s32)sizeof(hdr) ||
	    !pkg->param_out || pkg->out_size < 4)
		return -EINVAL;

	if (copy_from_user(&hdr, pkg->param_in, sizeof(hdr)))
		return -EFAULT;

	f = fdget(hdr.ge_fd);
	if (!f.file || f.file->f_op != &ged_ge_fops) {
		err = GED_ERROR_INVALID_PARAMS;
		goto out_put;
	}
	obj = f.file->private_data;

	if (hdr.region_id < 0 || (u32)hdr.region_id >= obj->region_num ||
	    hdr.u32_offset < 0 || hdr.u32_size < 0) {
		err = GED_ERROR_INVALID_PARAMS;
		goto out_put;
	}

	off_b = (u64)hdr.u32_offset * 4;
	len_b = (u64)hdr.u32_size * 4;
	if (off_b + len_b > obj->region_sizes[hdr.region_id] ||
	    sizeof(hdr) + len_b > (u64)pkg->in_size) {
		err = GED_ERROR_INVALID_PARAMS;
		goto out_put;
	}

	if (len_b > 0) {
		mutex_lock(&obj->lock);
		if (copy_from_user(obj->data + obj->region_offsets[hdr.region_id] + off_b,
				   (u8 __user *)pkg->param_in + sizeof(hdr),
				   len_b)) {
			mutex_unlock(&obj->lock);
			fdput(f);
			return -EFAULT;
		}
		mutex_unlock(&obj->lock);
	}

out_put:
	fdput(f);
	if (copy_to_user(pkg->param_out, &err, sizeof(err)))
		return -EFAULT;
	return 0;
}

static long handle_ge_info(struct ged_bridge_package *pkg)
{
	struct ged_ge_info_out out = { .unique_id = 0, .err = GED_ERROR_INVALID_PARAMS, .pad = 0 };
	struct ged_ge_obj *obj;
	struct fd f;
	s32 ge_fd = -1;

	if (!pkg->param_in || pkg->in_size < 4 || !pkg->param_out || pkg->out_size < 16)
		return -EINVAL;

	if (copy_from_user(&ge_fd, pkg->param_in, sizeof(ge_fd)))
		return -EFAULT;

	f = fdget(ge_fd);
	if (f.file && f.file->f_op == &ged_ge_fops) {
		obj = f.file->private_data;
		out.unique_id = obj->unique_id;
		out.err = GED_OK;
	}
	fdput(f);

	if (copy_to_user(pkg->param_out, &out, sizeof(out)))
		return -EFAULT;
	return 0;
}

static long ged_proc_ioctl(struct file *file, unsigned int cmd, unsigned long arg)
{
	struct ged_bridge_package pkg;
	unsigned int nr;

	if (copy_from_user(&pkg, (void __user *)arg, sizeof(pkg)))
		return -EFAULT;

	nr = _IOC_NR(pkg.func_id);
	switch (nr) {
	case GED_BRIDGE_COMMAND_GE_ALLOC:
		return handle_ge_alloc(&pkg);
	case GED_BRIDGE_COMMAND_GE_GET:
		return handle_ge_get(&pkg);
	case GED_BRIDGE_COMMAND_GE_SET:
		return handle_ge_set(&pkg);
	case GED_BRIDGE_COMMAND_GE_INFO:
		return handle_ge_info(&pkg);
	default:
		if (pkg.param_out && pkg.out_size > 0 && pkg.out_size <= 4096) {
			if (clear_user(pkg.param_out, pkg.out_size))
				return -EFAULT;
		}
		return 0;
	}
}

static int ged_proc_open(struct inode *inode, struct file *file)
{
	return 0;
}

static int ged_proc_release(struct inode *inode, struct file *file)
{
	return 0;
}

static const struct proc_ops ged_proc_ops = {
	.proc_open = ged_proc_open,
	.proc_release = ged_proc_release,
	.proc_ioctl = ged_proc_ioctl,
	.proc_compat_ioctl = ged_proc_ioctl,
};

static int __init tb330xu_ged_ge_init(void)
{
	g_ged_proc = proc_create("ged", 0666, NULL, &ged_proc_ops);
	if (!g_ged_proc) {
		pr_err("tb330xu_ged_ge: failed to create /proc/ged\n");
		return -ENOMEM;
	}
	pr_info("tb330xu_ged_ge: /proc/ged metadata shim ready\n");
	return 0;
}

static void __exit tb330xu_ged_ge_exit(void)
{
	if (g_ged_proc)
		remove_proc_entry("ged", NULL);
	pr_info("tb330xu_ged_ge: unloaded\n");
}

module_init(tb330xu_ged_ge_init);
module_exit(tb330xu_ged_ge_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("TB330XU Ubuntu Port");
MODULE_DESCRIPTION("Minimal /proc/ged ged_ge metadata shim for MT6768 gralloc/camera");

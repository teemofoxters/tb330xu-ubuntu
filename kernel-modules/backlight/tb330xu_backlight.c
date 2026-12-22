// SPDX-License-Identifier: GPL-2.0
/*
 * tb330xu_backlight.c — Exposes MediaTek's /sys/class/leds/lcd-backlight
 * as a standard Linux /sys/class/backlight/lcd-backlight device so GNOME
 * (gsd-power) and brightnessctl show the brightness slider under mediatek-drm.
 */

#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/init.h>
#include <linux/backlight.h>
#include <linux/fb.h>
#include <linux/leds.h>
#include <linux/device.h>
#include <linux/platform_device.h>

static struct backlight_device *g_bl_dev;
static struct device *g_led_dev;
static struct led_classdev *g_led_cdev;

static int tb330xu_bl_update_status(struct backlight_device *bd)
{
	int level = bd->props.brightness;

	if (!g_led_cdev)
		return -ENODEV;

	if (bd->props.power != FB_BLANK_UNBLANK ||
	    bd->props.fb_blank != FB_BLANK_UNBLANK ||
	    (bd->props.state & (BL_CORE_FBBLANK | BL_CORE_SUSPENDED)))
		level = 0;

	level = clamp(level, 0, (int)g_led_cdev->max_brightness);
	led_set_brightness(g_led_cdev, level);
	return 0;
}

static int tb330xu_bl_get_brightness(struct backlight_device *bd)
{
	if (!g_led_cdev)
		return 0;
	return g_led_cdev->brightness;
}

static const struct backlight_ops tb330xu_bl_ops = {
	.update_status = tb330xu_bl_update_status,
	.get_brightness = tb330xu_bl_get_brightness,
};

static int __init tb330xu_backlight_init(void)
{
	struct device *parent;
	struct backlight_properties props;

	parent = bus_find_device_by_name(&platform_bus_type, NULL, "soc:mtk_leds");
	if (!parent) {
		pr_err("tb330xu_backlight: soc:mtk_leds platform device not found\n");
		return -ENODEV;
	}

	g_led_dev = device_find_child_by_name(parent, "lcd-backlight");
	put_device(parent);
	if (!g_led_dev) {
		pr_err("tb330xu_backlight: lcd-backlight child device not found\n");
		return -ENODEV;
	}

	g_led_cdev = dev_get_drvdata(g_led_dev);
	if (!g_led_cdev) {
		put_device(g_led_dev);
		g_led_dev = NULL;
		pr_err("tb330xu_backlight: lcd-backlight has no led_classdev\n");
		return -ENODEV;
	}

	memset(&props, 0, sizeof(props));
	props.type = BACKLIGHT_RAW;
	props.max_brightness = g_led_cdev->max_brightness ? g_led_cdev->max_brightness : 255;
	props.brightness = clamp((int)g_led_cdev->brightness, 0, props.max_brightness);
	props.power = FB_BLANK_UNBLANK;

	g_bl_dev = backlight_device_register("lcd-backlight", g_led_dev, NULL,
					     &tb330xu_bl_ops, &props);
	if (IS_ERR(g_bl_dev)) {
		int err = PTR_ERR(g_bl_dev);
		g_bl_dev = NULL;
		g_led_cdev = NULL;
		put_device(g_led_dev);
		g_led_dev = NULL;
		pr_err("tb330xu_backlight: register failed: %d\n", err);
		return err;
	}
	pr_info("tb330xu_backlight: /sys/class/backlight/lcd-backlight ready (brightness=%d/%d)\n",
		props.brightness, props.max_brightness);
	return 0;
}

static void __exit tb330xu_backlight_exit(void)
{
	if (g_bl_dev) {
		backlight_device_unregister(g_bl_dev);
		g_bl_dev = NULL;
	}
	g_led_cdev = NULL;
	if (g_led_dev) {
		put_device(g_led_dev);
		g_led_dev = NULL;
	}
}

module_init(tb330xu_backlight_init);
module_exit(tb330xu_backlight_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("TB330XU Ubuntu Port");
MODULE_DESCRIPTION("Bridge /sys/class/leds/lcd-backlight to /sys/class/backlight/lcd-backlight");

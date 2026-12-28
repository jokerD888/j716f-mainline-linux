/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * Minimal ARM64 Linux Image header & entry stub for TB-J716F DTB chainload shim.
 *
 * Qualcomm ZUI 15 ABL boots this shim using the stock base DTB + untouched dtbo_b
 * overlay, then hands off at EL1 with x0 = ABL FDT (containing initrd-start/end
 * and RAM layout). We copy initrd bounds into our embedded mainline DTB, relocate
 * the embedded mainline Linux Image to a 2 MiB-aligned boundary, clean caches,
 * and jump directly to mainline Linux.
 */

.section .text.head, "ax"
.global _head
.global _start

_head:
	b	_start                  /* code0: branch to entry */
	.word	0                       /* code1 */
	.quad	0x80000                 /* text_offset (matches stock Image) */
	.quad	0x2200000               /* image_size (patched by packer) */
	.quad	0xa                     /* flags: LE, 4K pages, anywhere */
	.quad	0                       /* res2 */
	.quad	0                       /* res3 */
	.quad	0                       /* res4 */
	.word	0x644d5241              /* magic: "ARM\x64" */
	.word	0                       /* res5 */

/*
 * Offset 0x40: struct shim_meta (48 bytes), filled by pack-boot-p0.sh
 */
.global _shim_meta
_shim_meta:
	.quad	0                       /* +0x00 dtb_offset */
	.quad	0                       /* +0x08 dtb_size */
	.quad	0                       /* +0x10 kernel_offset */
	.quad	0                       /* +0x18 kernel_file_sz */
	.quad	0                       /* +0x20 kernel_text_off */
	.quad	0                       /* +0x28 kernel_img_sz */

.align 4
_start:
	/* Mask DAIF interrupts just in case */
	msr	daifset, #0xf

	/* Compute runtime shim_base PC-relatively; stack sits at shim_base + 0x4000 */
	adr	x1, _head
	add	x2, x1, #0x4000
	mov	sp, x2

	/* Reserve 16-byte aligned slot for out_dtb */
	sub	sp, sp, #16
	mov	x2, sp
	bl	shim_main               /* returns x0 = kernel_entry */

	mov	x4, x0
	ldr	x0, [sp]                /* x0 = mainline DTB physical address */
	mov	x1, xzr
	mov	x2, xzr
	mov	x3, xzr
	br	x4

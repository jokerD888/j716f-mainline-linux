/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * Minimal freestanding ARM64 FDT patcher + kernel relocator for TB-J716F.
 * Compiled with -fPIE -mstrict-align -mgeneral-regs-only -ffreestanding
 * so every memory access is safe even with MMU disabled (Device-nGnRnE).
 */

#include <stdint.h>
#include <stddef.h>

#define FDT_MAGIC       0xd00dfeedU
#define FDT_BEGIN_NODE  0x00000001U
#define FDT_END_NODE    0x00000002U
#define FDT_PROP        0x00000003U
#define FDT_NOP         0x00000004U
#define FDT_END         0x00000009U

struct shim_meta {
	uint64_t dtb_offset;
	uint64_t dtb_size;
	uint64_t kernel_offset;
	uint64_t kernel_file_sz;
	uint64_t kernel_text_off;
	uint64_t kernel_img_sz;
};

static inline uint32_t read_be32(const uint8_t *p)
{
	return ((uint32_t)p[0] << 24) |
	       ((uint32_t)p[1] << 16) |
	       ((uint32_t)p[2] << 8)  |
	       ((uint32_t)p[3]);
}

static inline uint64_t read_be64(const uint8_t *p)
{
	return ((uint64_t)read_be32(p) << 32) | (uint64_t)read_be32(p + 4);
}

static inline void write_be64(uint8_t *p, uint64_t v)
{
	p[0] = (uint8_t)(v >> 56);
	p[1] = (uint8_t)(v >> 48);
	p[2] = (uint8_t)(v >> 40);
	p[3] = (uint8_t)(v >> 32);
	p[4] = (uint8_t)(v >> 24);
	p[5] = (uint8_t)(v >> 16);
	p[6] = (uint8_t)(v >> 8);
	p[7] = (uint8_t)(v);
}

static int str_eq_bounded(const char *a, const char *b, uint32_t max_a)
{
	uint32_t i = 0;
	while (i < max_a && a[i] && b[i]) {
		if (a[i] != b[i])
			return 0;
		i++;
	}
	return (i < max_a) && (a[i] == '\0') && (b[i] == '\0');
}

static int node_name_matches(const char *node, const char *target)
{
	while (*target) {
		if (*node != *target)
			return 0;
		node++;
		target++;
	}
	return (*node == '\0' || *node == '@');
}

static uint32_t align4(uint32_t v)
{
	return (v + 3U) & ~3U;
}

/*
 * Find a property inside a top-level child node (depth == 1, e.g. "chosen" or
 * "memory") of an FDT blob. Returns pointer to property value and writes byte
 * length into *out_len, or NULL if not found.
 */
static uint8_t *fdt_find_top_prop(uint8_t *fdt, const char *target_node,
				  const char *target_prop, uint32_t *out_len)
{
	if (!fdt || read_be32(fdt) != FDT_MAGIC)
		return NULL;

	uint32_t total_sz    = read_be32(fdt + 4);
	uint32_t off_struct  = read_be32(fdt + 8);
	uint32_t off_strings = read_be32(fdt + 12);
	uint32_t sz_struct   = read_be32(fdt + 36);

	if (total_sz < 40U || off_struct >= total_sz || off_strings >= total_sz)
		return NULL;

	uint32_t pos = off_struct;
	uint32_t avail_struct = total_sz - off_struct;
	uint32_t end = off_struct + (sz_struct < avail_struct ? sz_struct : avail_struct);

	int depth = -1;
	int in_target = 0;

	while (pos <= end && end - pos >= 4U) {
		uint32_t tok = read_be32(fdt + pos);
		pos += 4;

		if (tok == FDT_BEGIN_NODE) {
			const char *name = (const char *)(fdt + pos);
			uint32_t nlen = 0;
			while (pos + nlen < end && name[nlen] != '\0')
				nlen++;
			if (pos + nlen >= end)
				break;
			pos = align4(pos + nlen + 1U);
			depth++;
			if (depth == 1 && node_name_matches(name, target_node))
				in_target = 1;
		} else if (tok == FDT_END_NODE) {
			if (depth < 0)
				break;
			if (depth == 1)
				in_target = 0;
			depth--;
		} else if (tok == FDT_PROP) {
			if (end - pos < 8U)
				break;
			uint32_t plen = read_be32(fdt + pos);
			uint32_t nameoff = read_be32(fdt + pos + 4);
			pos += 8;
			if (plen > end - pos)
				break;
			if (in_target && depth == 1 && nameoff < total_sz - off_strings) {
				const char *pname = (const char *)(fdt + off_strings + nameoff);
				uint32_t max_name = total_sz - off_strings - nameoff;
				if (str_eq_bounded(pname, target_prop, max_name)) {
					if (out_len)
						*out_len = plen;
					return fdt + pos;
				}
			}
			uint32_t aligned = align4(plen);
			if (aligned < plen || aligned > end - pos)
				break;
			pos += aligned;
		} else if (tok == FDT_NOP) {
			continue;
		} else if (tok == FDT_END) {
			break;
		} else {
			break;
		}
	}
	return NULL;
}

static int fdt_read_u64_prop(uint8_t *fdt, const char *node, const char *prop, uint64_t *val)
{
	uint32_t len = 0;
	uint8_t *p = fdt_find_top_prop(fdt, node, prop, &len);
	if (!p)
		return 0;
	if (len == 8) {
		*val = read_be64(p);
		return 1;
	}
	if (len == 4) {
		*val = (uint64_t)read_be32(p);
		return 1;
	}
	return 0;
}

void shim_patch_dtb(uint8_t *abl_fdt, uint8_t *ml_fdt)
{
	uint64_t initrd_start = 0, initrd_end = 0;
	uint32_t plen = 0;
	uint8_t *dst;

	if (fdt_read_u64_prop(abl_fdt, "chosen", "linux,initrd-start", &initrd_start) &&
	    fdt_read_u64_prop(abl_fdt, "chosen", "linux,initrd-end", &initrd_end) &&
	    initrd_end > initrd_start) {
		dst = fdt_find_top_prop(ml_fdt, "chosen", "linux,initrd-start", &plen);
		if (dst && plen == 8)
			write_be64(dst, initrd_start);
		dst = fdt_find_top_prop(ml_fdt, "chosen", "linux,initrd-end", &plen);
		if (dst && plen == 8)
			write_be64(dst, initrd_end);
	}

	/* Also propagate /memory reg if ABL reports the exact same 2-bank (32-byte) layout */
	uint32_t abl_mlen = 0, ml_mlen = 0;
	uint8_t *abl_mreg = fdt_find_top_prop(abl_fdt, "memory", "reg", &abl_mlen);
	uint8_t *ml_mreg  = fdt_find_top_prop(ml_fdt, "memory", "reg", &ml_mlen);
	if (abl_mreg && ml_mreg && abl_mlen == ml_mlen) {
		for (uint32_t i = 0; i < abl_mlen; i++)
			ml_mreg[i] = abl_mreg[i];
	}
}

#ifndef SHIM_HOST_TEST
static void clean_dcache_range(uint64_t start, uint64_t size)
{
	uint64_t addr = start & ~63ULL;
	uint64_t end  = start + size;
	while (addr < end) {
		/* Clean and invalidate to PoC per ARM64 boot protocol (MMU off) */
		__asm__ volatile("dc civac, %0" :: "r"(addr) : "memory");
		addr += 64;
	}
	__asm__ volatile("dsb sy\n"
			 "ic iallu\n"
			 "dsb sy\n"
			 "isb\n" ::: "memory");
}

static void memmove_u64(uint64_t dst_addr, uint64_t src_addr, uint64_t len)
{
	uint64_t words = (len + 7ULL) >> 3;
	volatile uint64_t *dst = (volatile uint64_t *)dst_addr;
	const volatile uint64_t *src = (const volatile uint64_t *)src_addr;

	if (dst_addr == src_addr || words == 0)
		return;

	if (dst_addr > src_addr) {
		while (words > 0) {
			words--;
			dst[words] = src[words];
		}
	} else {
		for (uint64_t i = 0; i < words; i++)
			dst[i] = src[i];
	}
}

uint64_t shim_main(void *abl_fdt, uint64_t shim_base, uint64_t *out_dtb)
{
	const struct shim_meta *meta = (const struct shim_meta *)(shim_base + 0x40ULL);

	uint64_t ml_dtb_addr = shim_base + meta->dtb_offset;
	uint64_t k_src       = shim_base + meta->kernel_offset;
	uint64_t k_file_sz   = meta->kernel_file_sz;
	uint64_t k_text_off  = meta->kernel_text_off;

	/* 1. Patch initrd-start/end (and memory reg) from ABL FDT into mainline DTB */
	shim_patch_dtb((uint8_t *)abl_fdt, (uint8_t *)ml_dtb_addr);

	/* 2. Relocate mainline Linux Image to next 2 MiB boundary + text_offset */
	uint64_t k_dst = ((k_src + 0x1fffffULL) & ~0x1fffffULL) + k_text_off;
	memmove_u64(k_dst, k_src, k_file_sz);

	/* 3. Clean+invalidate caches to PoC (including kernel BSS tail) before jumping to Linux */
	clean_dcache_range(ml_dtb_addr, meta->dtb_size);
	clean_dcache_range(k_dst, meta->kernel_img_sz > k_file_sz ? meta->kernel_img_sz : k_file_sz);

	*out_dtb = ml_dtb_addr;
	return k_dst;
}
#endif

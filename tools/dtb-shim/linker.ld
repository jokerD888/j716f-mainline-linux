ENTRY(_head)
SECTIONS
{
	. = 0x0;
	.text : {
		*(.text.head)
		*(.text*)
	}
	.rodata : ALIGN(8) {
		*(.rodata*)
	}
	.data : ALIGN(8) {
		*(.data*)
	}
	/DISCARD/ : {
		*(.comment*)
		*(.note*)
		*(.eh_frame*)
		*(.bss*)
		*(COMMON)
	}
}

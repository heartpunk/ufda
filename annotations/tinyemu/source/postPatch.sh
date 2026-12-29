 sed -i 's/^#define COUNTEREN_MASK .*/#define COUNTEREN_MASK 7/' riscv_cpu.c
 echo 'uint64_t tiny_read_time(void *machine) { return rtc_get_time(machine); }' >> riscv_machine.c
 sed -i '/case 0xc00: .*ucycle/i\    case 0xc01: { extern uint64_t tiny_read_time(void *); if (s->priv < PRV_M && !(s->mcounteren \& 2)) goto invalid_csr; if (s->priv < PRV_S && !(s->scounteren \& 2)) goto invalid_csr; val = tiny_read_time(s->mem_map->opaque); break; }' riscv_cpu.c
 sed -i '/case 0xf14:/i\    case 0xf11: case 0xf12: case 0xf13: val = 0; break;' riscv_cpu.c
 sed -i '/"ucb,htif0");/a\    { uint32_t regs[] = {0,0x40008008,0,8,0,0x40008000,0,8}; fdt_prop_tab_u32(s,"reg",regs,8); }' riscv_machine.c

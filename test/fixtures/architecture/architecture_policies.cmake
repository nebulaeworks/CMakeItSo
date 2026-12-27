arch_group(outside HEADERS stm32*.h)
arch_group(drivers FILES card/src/driver.c)
arch_group(top SUBSYSTEMS panel)
arch_group(middle SUBSYSTEMS card audio)
arch_group(bottom SUBSYSTEMS wire rates)

arch_policy(GLOBAL LAYERS top middle bottom FAIL)
arch_policy(GLOBAL MAX_DEPENDENCIES 3 WARN)
arch_policy(GLOBAL HEADERS_COMPILE_AS_CXX FAIL)
arch_policy(GROUP outside ONLY_USED_BY drivers FAIL
    BECAUSE "the rest has to run on a computer"
    INSTEAD "Add a function to driver.c")

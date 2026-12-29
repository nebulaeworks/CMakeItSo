# What behaviour_preset(embedded) sets: the same as recommended, and more for a program
# that runs on a microcontroller. docs/behaviour.md says what each rule finds.
include("${CMAKE_CURRENT_LIST_DIR}/recommended_preset.cmake")

behaviour_preset_rule(RECURSION FAIL)
behaviour_preset_rule(VARIABLE_ARRAY FAIL)
behaviour_preset_rule(FLOAT_EQUALITY WARN)
behaviour_preset_rule(MAX_STACK_BYTES 1024 WARN)

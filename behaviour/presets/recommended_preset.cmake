# What behaviour_preset(recommended) sets, which is for any project. docs/behaviour.md
# says what each rule finds.

behaviour_preset_rule(MEMORY_ERROR WARN)
behaviour_preset_rule(UNINITIALISED WARN)
behaviour_preset_rule(LEAK WARN)
behaviour_preset_rule(BAD_ARITHMETIC WARN)
behaviour_preset_rule(LOSSY_CONVERSION WARN)
behaviour_preset_rule(MISSED_CASE WARN)
behaviour_preset_rule(IGNORED_FAILURE WARN)
behaviour_preset_rule(SUSPICIOUS_CODE WARN)
behaviour_preset_rule(MISSING_CONST WARN)
behaviour_preset_rule(WASTED_WORK WARN)
behaviour_preset_rule(NOT_PORTABLE WARN)
behaviour_preset_rule(SANITIZED_TESTS FAIL)

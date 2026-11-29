Local fork of prponkshe/mango-displays 1.3.1 (id kyle/mango-displays) so Noctalia
updates can't overwrite the fixes:
1. layout.luau writes `monitor_rule=` (mango 0.18.5 renamed it from `monitorrule=`);
   still reads the old spelling.
2. layout.luau sorts outputs left-to-right by position so the picker order matches the desk.

STAGED CONFIGURATION - NOT INSTALLED NATIVE PRESETS

The three .ini files are exact requested source configurations, not files
that the panel has been verified to import. MinimumLot is a source requirement,
not a verified native key. Native patch text files contain only established
key mappings; they are incomplete and must not be loaded as presets.

Blocked native mappings:
- Cash-risk lot_mode code (sample lot_mode=1 corresponds to Balance %).
- Break-even 1R trigger mode and be_start representation.
- EUR partial TP: R trigger mode, percent volume mode, and minimum-lot gate.

To establish these mappings, save a native preset through the panel with
Cash Risk=2.00, BE trigger=1R, and EUR partial TP=50% at 1R. Confirm whether
the panel supports a minimum-lot condition; otherwise keep EUR partial TP OFF
below 0.02 lot manually. Do not infer enum values from option ordering.

The original preset-1.ini and installed files are unchanged.
Symbol scope selects a symbol; it does not provide magic-number isolation.
Broker point/stops checks and demo loading have not been performed.
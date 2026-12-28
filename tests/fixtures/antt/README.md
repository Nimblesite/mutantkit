# AnTT fixture [GENERATOR-ANTT]

`project/` is a small AnTT library written for this test. `tokens/` is what AnTT itself (`antt tokens`, commit `3237c1496bb7566637d2bacf51c67d8c984d4e56`) says about it, recorded on 28 December 2026, because building AnTT is too slow for CI. Cut to the fields the generator reads; the paths became `/demo` and `/std`, and `Nat.json` keeps only the constructors and operators that AnTT's `std.Nat` declares.

`Shape.json` and `Odd.json` are written by hand, for shapes of code that would each need a library of their own.

The mutants the tests expect were written by reading `project/src`, not copied from the generator. With that same AnTT, all 33 of them were accepted by `antt check` (`mutantkit run … --build antt check src`: 0 compile errors).

/// Public, source_gen-free surface of the generator registry for tooling
/// (nitrogen CLI, metadata inspection, tests). Importing this does not pull
/// in `build`, `analyzer` or `source_gen`.
library;

export 'src/generators/native_generator_facade.dart';
export 'src/build_extensions.dart';

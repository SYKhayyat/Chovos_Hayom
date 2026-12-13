import 'dart:io';

import 'package:chv/args.dart';
import 'package:chv/commands.dart';

/// `chv` — the command line for a Chovos Hayom profile.
///
/// Everything it does is a fold over the profile file: no server, no cache, no second copy of the
/// truth. Run it beside the app on the same file and the two agree, because they agree on the model.
void main(List<String> argv) {
  final out = stdout.writeln;
  final err = stderr.writeln;

  if (argv.isEmpty || argv.first == '--help' || argv.first == '-h' || argv.first == 'help') {
    _help(out);
    return;
  }

  final profileIndex = argv.indexOf('--profile');
  final profile = profileIndex >= 0 && profileIndex + 1 < argv.length ? argv[profileIndex + 1] : null;

  try {
    final opts = Opts.parse(argv);
    final code = Cli(say: out, warn: err, profile: profile).run(opts);
    exit(code);
  } on Usage catch (e) {
    if (e.message.isNotEmpty) err(e.message);
    err('');
    err('chv <command> [options] — try chv --help');
    exit(2);
  } on FormatException catch (e) {
    err('error: ${e.message}');
    exit(1);
  } on ArgumentError catch (e) {
    err('error: ${e.message}');
    exit(1);
  } on FileSystemException catch (e) {
    err('error: ${e.message} (${e.path})');
    exit(1);
  }
}

void _help(void Function(String) out) {
  out('chv — see the day, mark units, edit a plan.  (Chovos Hayom)');
  out('');
  for (final line in Cli.commands.values) {
    out('  $line');
  }
  out('');
  out('options');
  out('  --profile <file>   use this profile (default ~/.chovos-hayom/profile.json, or \$CHV_PROFILE)');
  out('  --date <day>       the day to act on (default today, or \$CHV_TODAY)');
  out('');
  out('the profile is one JSON file and it is also the backup. One writer at a time.');
  out('every number it prints is a fold over the log — nothing derived is stored.');
}

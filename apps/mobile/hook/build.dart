import 'package:code_assets/code_assets.dart';
import 'package:flutter_rust_bridge_hooks/flutter_rust_bridge_hooks.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;

    // This package targets Android and iOS. Windows is used as a Flutter test
    // host in development; widget/unit tests inject a fake SearchEngineBridge
    // and do not need a Windows Rust library.
    if (input.config.code.targetOS.name == 'windows') return;

    await const FlutterRustBridgeNativeAssetsBuilder(
      cratePath: '../../crates/native_bridge',
    ).run(input: input, output: output);
  });
}

import 'package:koi_printer_editor/widgets/center_canvas.dart';
import 'package:koi_printer_editor/widgets/left_palette.dart';
import 'package:koi_printer_editor/widgets/right_inspector.dart';
import 'package:koi_printer_editor/widgets/top_toolbar.dart';
import 'package:material_ui/material_ui.dart';

class EditorScreen extends StatelessWidget {
  const EditorScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Column(
        children: [
          TopToolbar(),
          Expanded(
            child: Row(
              children: [
                LeftPalette(),
                Expanded(child: CenterCanvas()),
                RightInspector(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

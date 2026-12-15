import 'package:flutter/material.dart';

import '../../../core/widgets/state_message.dart';

/// File manager entry (design.md §4.6).
///
/// Storage access (MediaStore + Storage Access Framework folder grants) is
/// implemented in Phase 3. No permission is requested until then.
class FilesScreen extends StatelessWidget {
  const FilesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Files')),
      body: const StateMessage(
        kind: StateKind.info,
        icon: Icons.folder_open_outlined,
        title: 'Folder access is not set up yet',
        message:
            'MediaPro will browse your media and the folders you choose. '
            "It only opens locations Android lets you grant, and it can't "
            "read other apps' private storage.",
      ),
    );
  }
}

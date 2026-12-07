import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

/// Worker supplied work samples. These are not identity or skill verification.
class WorkerPortfolio extends StatefulWidget {
  const WorkerPortfolio({
    super.key,
    required this.workerId,
    this.editable = false,
  });

  final String workerId;
  final bool editable;

  @override
  State<WorkerPortfolio> createState() => _WorkerPortfolioState();
}

class _WorkerPortfolioState extends State<WorkerPortfolio> {
  bool _busy = false;

  CollectionReference<Map<String, dynamic>> get _items => FirebaseFirestore
      .instance
      .collection('worker_portfolios')
      .doc(widget.workerId)
      .collection('items');

  Future<void> _add() async {
    final navigator = Navigator.of(context, rootNavigator: true);
    final titleController = TextEditingController();
    String kind = 'work';
    final dialog = DialogRoute<(String, String)>(
      context: context,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      builder: (_) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('Add a work sample'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Clients will be able to see the image and title.'),
              const SizedBox(height: 12),
              TextField(
                controller: titleController,
                maxLength: 80,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Short title'),
              ),
              DropdownButtonFormField<String>(
                initialValue: kind,
                decoration: const InputDecoration(labelText: 'Type'),
                items: const [
                  DropdownMenuItem(value: 'work', child: Text('Work photo')),
                  DropdownMenuItem(
                    value: 'certificate',
                    child: Text('Certificate'),
                  ),
                ],
                onChanged: (value) => refresh(() => kind = value ?? 'work'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final title = titleController.text.trim();
                if (title.isEmpty) return;
                Navigator.pop(context, (title, kind));
              },
              child: const Text('Choose image'),
            ),
          ],
        ),
      ),
    );
    final details = await navigator.push(dialog);
    // The text field still uses its controller during the exit animation.
    await dialog.completed;
    titleController.dispose();
    if (details == null || !mounted) return;

    setState(() => _busy = true);
    try {
      final selected = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1600,
        maxHeight: 1600,
      );
      if (selected == null || !mounted) return;
      final bytes = await selected.readAsBytes();
      if (!mounted) return;
      if (bytes.length > 5 * 1024 * 1024) {
        throw const FormatException('Choose an image smaller than 5 MB.');
      }
      final contentType = portfolioImageContentType(bytes);
      if (contentType == null) {
        throw const FormatException('Choose a JPEG, PNG, or WebP image.');
      }
      final document = _items.doc();
      final storagePath = 'worker_portfolios/${widget.workerId}/${document.id}';
      final storage = FirebaseStorage.instance.ref(storagePath);
      await storage.putData(bytes, SettableMetadata(contentType: contentType));
      try {
        await document.set({
          'title': details.$1,
          'kind': details.$2,
          'storagePath': storagePath,
          'createdAt': FieldValue.serverTimestamp(),
        });
      } catch (_) {
        await storage.delete();
        rethrow;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Work sample added to your profile.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is FormatException
                  ? error.message
                  : 'Could not upload the image. Please try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(QueryDocumentSnapshot<Map<String, dynamic>> item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove work sample?'),
        content: const Text(
          'This image will disappear from your public profile.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await item.reference.delete();
      await FirebaseStorage.instance
          .ref('worker_portfolios/${widget.workerId}/${item.id}')
          .delete();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not remove the image. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(
    BuildContext context,
  ) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
    stream: _items.orderBy('createdAt', descending: true).snapshots(),
    builder: (context, snapshot) {
      final items = snapshot.data?.docs ?? const [];
      if (!widget.editable && items.isEmpty && !snapshot.hasError) {
        return const SizedBox.shrink();
      }
      return Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Work & certificates',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (widget.editable)
                    IconButton(
                      key: const ValueKey('add-worker-portfolio'),
                      tooltip: 'Add work sample',
                      onPressed: _busy ? null : _add,
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                    ),
                ],
              ),
              const Text(
                'Uploaded by the worker; not independently verified.',
                style: TextStyle(fontSize: 12),
              ),
              if (_busy) const LinearProgressIndicator(),
              if (snapshot.hasError)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text('Could not load work samples.'),
                )
              else if (items.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text(
                    'Add a photo of your work or a certificate to show clients.',
                  ),
                ),
              for (final item in items)
                _PortfolioTile(
                  item: item,
                  workerId: widget.workerId,
                  onRemove: widget.editable && !_busy
                      ? () => _remove(item)
                      : null,
                ),
            ],
          ),
        ),
      );
    },
  );
}

String? portfolioImageContentType(List<int> bytes) {
  if (bytes.length >= 3 &&
      bytes[0] == 0xff &&
      bytes[1] == 0xd8 &&
      bytes[2] == 0xff) {
    return 'image/jpeg';
  }
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4e &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0d &&
      bytes[5] == 0x0a &&
      bytes[6] == 0x1a &&
      bytes[7] == 0x0a) {
    return 'image/png';
  }
  if (bytes.length >= 12 &&
      String.fromCharCodes(bytes.take(4)) == 'RIFF' &&
      String.fromCharCodes(bytes.skip(8).take(4)) == 'WEBP') {
    return 'image/webp';
  }
  return null;
}

class _PortfolioTile extends StatelessWidget {
  const _PortfolioTile({
    required this.item,
    required this.workerId,
    this.onRemove,
  });
  final QueryDocumentSnapshot<Map<String, dynamic>> item;
  final String workerId;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final data = item.data();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FutureBuilder<String>(
            future: FirebaseStorage.instance
                .ref('worker_portfolios/$workerId/${item.id}')
                .getDownloadURL(),
            builder: (context, image) => AspectRatio(
              aspectRatio: 4 / 3,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: image.hasData
                    ? Image.network(
                        image.data!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const Center(
                          child: Icon(Icons.broken_image_outlined),
                        ),
                      )
                    : const Center(child: Icon(Icons.image_outlined)),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (data['title'] ?? '').toString(),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      data['kind'] == 'certificate'
                          ? 'Certificate'
                          : 'Work photo',
                    ),
                  ],
                ),
              ),
              if (onRemove != null)
                IconButton(
                  tooltip: 'Remove work sample',
                  onPressed: onRemove,
                  icon: const Icon(Icons.delete_outline),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/app_provider.dart';
import '../../widgets/header_background.dart';

class EditProfilePage extends StatefulWidget {
  const EditProfilePage({super.key});

  @override
  State<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends State<EditProfilePage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _address;
  Uint8List? _photo;
  String _photoExtension = 'jpg';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final user = context.read<AppProvider>().currentUser;
    _name = TextEditingController(text: user?.fullName);
    _phone = TextEditingController(text: user?.phone);
    _address = TextEditingController(text: user?.address);
    _photo = user?.profilePhoto;
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final error = await context.read<AppProvider>().updateProfile(
      fullName: _name.text,
      phone: _phone.text,
      address: _address.text,
      profilePhoto: _photo,
      profilePhotoExtension: _photoExtension,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (error != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    Navigator.pop(context);
  }

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'Required' : null;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const HeaderAppBar(title: Text('Edit profile')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Center(
              child: Stack(
                children: [
                  CircleAvatar(
                    radius: 46,
                    backgroundImage: _photo != null
                        ? MemoryImage(_photo!)
                        : context
                                  .read<AppProvider>()
                                  .currentUser
                                  ?.profilePhotoUrl !=
                              null
                        ? NetworkImage(
                            context
                                .read<AppProvider>()
                                .currentUser!
                                .profilePhotoUrl!,
                          )
                        : null,
                    child:
                        _photo == null &&
                            context
                                    .read<AppProvider>()
                                    .currentUser
                                    ?.profilePhotoUrl ==
                                null
                        ? const Icon(Icons.person, size: 46)
                        : null,
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: IconButton.filled(
                      onPressed: () async {
                        final result = await FilePicker.platform.pickFiles(
                          type: FileType.image,
                          withData: true,
                        );
                        final bytes = result?.files.single.bytes;
                        if (bytes != null && mounted) {
                          setState(() {
                            _photo = bytes;
                            _photoExtension =
                                result!.files.single.extension?.toLowerCase() ??
                                'jpg';
                          });
                        }
                      },
                      icon: const Icon(Icons.camera_alt_outlined, size: 18),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Keep your contact details updated so other users can coordinate safely.',
              style: TextStyle(height: 1.4),
            ),
            const SizedBox(height: 20),
            TextFormField(
              initialValue: context.read<AppProvider>().currentUser?.email,
              readOnly: true,
              decoration: const InputDecoration(
                labelText: 'Account email',
                helperText: 'Use Firebase account settings to change email.',
                prefixIcon: Icon(Icons.email_outlined),
              ),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'Full name',
                prefixIcon: Icon(Icons.person_outline),
              ),
              validator: _required,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Phone number',
                prefixIcon: Icon(Icons.phone_outlined),
              ),
              validator: _required,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _address,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Address / shop address',
                prefixIcon: Icon(Icons.location_on_outlined),
              ),
              validator: _required,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_outlined),
              label: Text(_saving ? 'Saving...' : 'Save changes'),
            ),
          ],
        ),
      ),
    );
  }
}

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:latlong2/latlong.dart';

import '../../models/user_model.dart';
import '../../providers/app_provider.dart';
import '../../widgets/header_background.dart';
import '../../services/media_service.dart';
import '../../widgets/photo_crop_page.dart';
import 'location_picker_page.dart';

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
  // Only upload the photo again when the user picked a new one.
  bool _photoChanged = false;
  LatLng? _dropOff;
  bool _dropOffChanged = false;

  @override
  void initState() {
    super.initState();
    final user = context.read<AppProvider>().currentUser;
    _name = TextEditingController(text: user?.fullName);
    _phone = TextEditingController(text: user?.phone);
    _address = TextEditingController(text: user?.address);
    _photo = user?.profilePhoto;
    if (user != null && user.hasDropOff) {
      _dropOff = LatLng(user.dropOffLatitude!, user.dropOffLongitude!);
    }
  }

  Future<void> _pickDropOff() async {
    final picked = await Navigator.push<LatLng>(
      context,
      MaterialPageRoute(
        builder: (_) => LocationPickerPage(
          initial: _dropOff,
          title: 'Pin your drop-off point',
          hint:
              'Tap your shop or the place where households can bring '
              'recyclables. Do not pin your house if you do not accept '
              'walk-ins. This pin is public.',
        ),
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _dropOff = picked;
        _dropOffChanged = true;
      });
    }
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
    final messenger = ScaffoldMessenger.of(context);
    final error = await context.read<AppProvider>().updateProfile(
      fullName: _name.text,
      phone: _phone.text,
      address: _address.text,
      profilePhoto: _photoChanged ? _photo : null,
      profilePhotoExtension: _photoExtension,
      dropOff: _dropOffChanged ? _dropOff : null,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (error != null) {
      messenger.showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    messenger.showSnackBar(
      const SnackBar(content: Text('Your profile was updated.')),
    );
    Navigator.pop(context);
  }

  Future<void> _pickPhoto() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
    );
    final bytes = result?.files.single.bytes;
    if (bytes == null || !mounted) return;
    // Let the user move and zoom the photo, then confirm it.
    final cropped = await Navigator.push<Uint8List>(
      context,
      MaterialPageRoute(
        builder: (_) => PhotoCropPage(bytes: bytes, title: 'Adjust your photo'),
      ),
    );
    if (cropped == null || !mounted) return;
    setState(() {
      _photo = cropped;
      _photoExtension = 'png';
      _photoChanged = true;
    });
  }

  bool get _isAdmin =>
      context.read<AppProvider>().currentUser?.role == UserRole.admin;

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'Required' : null;

  /// The admin account does not need a phone number or address.
  String? _requiredUnlessAdmin(String? value) =>
      _isAdmin ? null : _required(value);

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
                        ? appImageProvider(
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
                      onPressed: _saving ? null : _pickPhoto,
                      icon: const Icon(Icons.camera_alt_outlined, size: 18),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(switch (context.read<AppProvider>().currentUser?.role) {
              UserRole.household =>
                'Your name, phone, email and address are private. Other '
                    'users only see your username, photo, role and ratings. '
                    'Your phone and pinned house are shared only with the '
                    'collector or junk shop whose offer you accept.',
              UserRole.collector || UserRole.junkShop =>
                'Your name, phone, email and address are private. Other '
                    'users only see your username, photo, role, ratings and '
                    'your public drop-off point. Your phone is shared only '
                    'with households after they accept your offer.',
              _ =>
                'This is the administrator account. Your details are not '
                    'shown to households, collectors or junk shops.',
            }, style: const TextStyle(height: 1.4)),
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
              validator: _requiredUnlessAdmin,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _address,
              maxLines: 2,
              decoration: InputDecoration(
                // Label matches the role: only junk shops have a shop.
                labelText: switch (context
                    .read<AppProvider>()
                    .currentUser
                    ?.role) {
                  UserRole.junkShop => 'Shop address',
                  UserRole.household => 'Home address',
                  UserRole.admin => 'Office address',
                  _ => 'Address',
                },
                prefixIcon: const Icon(Icons.location_on_outlined),
              ),
              validator: _requiredUnlessAdmin,
            ),
            if (context.read<AppProvider>().currentUser?.role ==
                    UserRole.collector ||
                context.read<AppProvider>().currentUser?.role ==
                    UserRole.junkShop) ...[
              const SizedBox(height: 14),
              Card(
                margin: EdgeInsets.zero,
                child: ListTile(
                  leading: const Icon(Icons.storefront_outlined),
                  title: const Text('Drop-off point (public)'),
                  subtitle: Text(
                    _dropOff == null
                        ? 'Not set. Pin it so households can bring their '
                              'recyclables to you.'
                        : 'Pinned at ${_dropOff!.latitude.toStringAsFixed(5)}, '
                              '${_dropOff!.longitude.toStringAsFixed(5)}',
                  ),
                  trailing: const Icon(Icons.edit_location_alt_outlined),
                  onTap: _pickDropOff,
                ),
              ),
            ],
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

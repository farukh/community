import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';
import '../../../data/models/contact_model.dart';
import '../../../data/repositories/contacts_repository.dart';
import '../../../shared/widgets/async_state_views.dart';
import '../admin_common.dart';

class AdminContactsScreen extends StatefulWidget {
  final ContactsRepository? repository;

  const AdminContactsScreen({super.key, this.repository});

  @override
  State<AdminContactsScreen> createState() => _AdminContactsScreenState();
}

class _AdminContactsScreenState extends State<AdminContactsScreen> {
  late final ContactsRepository _repository =
      widget.repository ?? ContactsRepository();
  List<ContactCategoryInfo> _categories = const [];
  List<CommunityContact> _contacts = const [];
  bool _loading = true;
  String? _error;
  final Set<int> _deleting = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _repository.fetchContacts(),
        _repository.fetchCategories(),
      ]);
      final contacts = results[0] as List<CommunityContact>;
      final categories = results[1] as List<ContactCategoryInfo>;
      if (!mounted) return;
      setState(() {
        _contacts = contacts;
        _categories = categories;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    }
  }

  Future<void> _addCategory() async {
    final category = await showDialog<ContactCategoryInfo>(
      context: context,
      builder: (_) => _AddCategoryDialog(repository: _repository),
    );
    if (!mounted || category == null) return;
    showAdminSuccess(context, '${category.name} added.');
    await _load();
  }

  List<ContactCategoryInfo> get _editableCategories => [
    ..._categories,
    for (final code in _contacts.map((c) => c.category).toSet())
      if (!_categories.any((c) => c.code == code))
        ContactCategoryInfo(code: code, name: code),
  ];

  Future<void> _openForm({CommunityContact? contact, String? category}) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _ContactForm(
          repository: _repository,
          contact: contact,
          categories: _categories,
          initialCategory: category,
        ),
      ),
    );
    if (mounted && saved == true) await _load();
  }

  Future<void> _delete(CommunityContact contact) async {
    if (_deleting.contains(contact.id)) return;
    if (!await confirmAdminDelete(context, contact.name) || !mounted) return;
    setState(() => _deleting.add(contact.id));
    try {
      await _repository.delete(contact.id);
      if (!mounted) return;
      setState(
        () => _contacts = _contacts.where((c) => c.id != contact.id).toList(),
      );
      showAdminSuccess(context, '${contact.name} deleted.');
    } catch (e) {
      if (mounted) handleAdminError(context, e);
    } finally {
      if (mounted) setState(() => _deleting.remove(contact.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: adminBackground,
      appBar: buildAdminAppBar('Contacts', onRefresh: _loading ? null : _load),
      floatingActionButton: _loading || _error != null || _categories.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _openForm(),
              backgroundColor: adminPrimary,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: const Text('Add contact'),
            ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) return const LoadingStateView();
    if (_error != null) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [ErrorStateView(message: _error!, onRetry: _load)],
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
        children: [
          const AdminHeaderCard(
            icon: Icons.contact_phone_outlined,
            title: 'Community Contacts',
            subtitle: 'Manage the numbers residents can call. Water and Shuttle contacts can also appear on those screens.',
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _addCategory,
              icon: const Icon(Icons.create_new_folder_outlined),
              label: const Text('Add category'),
            ),
          ),
          if (_contacts.isEmpty)
            const EmptyStateView(
              icon: Icons.contact_phone_outlined,
              title: 'No contacts yet',
              message: 'Tap "Add contact" to create the first number.',
            ),
          for (final category in _editableCategories)
            ..._buildCategory(category),
        ],
      ),
    );
  }

  List<Widget> _buildCategory(ContactCategoryInfo category) {
    final items = _contacts.where((c) => c.category == category.code).toList();
    final isRegistered = _categories.any((c) => c.code == category.code);
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact =
                constraints.maxWidth < 420 ||
                MediaQuery.textScalerOf(context).scale(16) > 21;
            final title = Text(
              category.name,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: adminPrimary,
              ),
            );
            final add = IconButton(
              tooltip: 'Add contact to ${category.name}',
              onPressed: () => _openForm(category: category.code),
              icon: const Icon(Icons.person_add_alt_1_outlined),
            );
            if (!isRegistered) return title;
            return compact
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [title, add],
                  )
                : Row(
                    children: [
                      Expanded(child: title),
                      add,
                    ],
                  );
          },
        ),
      ),
      if (items.isEmpty)
        const Padding(
          padding: EdgeInsets.only(left: 4, bottom: 8),
          child: Text('No contacts in this category yet.'),
        ),
      for (final contact in items)
        Card(
          color: Colors.white,
          margin: const EdgeInsets.only(bottom: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  contact.name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                for (final detail in [
                  contact.phoneNumber,
                  contact.secondaryNumber,
                  contact.description,
                ].whereType<String>())
                  Text(detail),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    IconButton(
                      tooltip: 'Edit ${contact.name}',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed:
                          _categories.isEmpty || _deleting.contains(contact.id)
                          ? null
                          : () => _openForm(contact: contact),
                    ),
                    if (_deleting.contains(contact.id))
                      const SizedBox(
                        width: 48,
                        height: 48,
                        child: Center(
                          child: SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      )
                    else
                      IconButton(
                        tooltip: 'Delete ${contact.name}',
                        icon: Icon(
                          Icons.delete_outline,
                          color: Colors.red.shade700,
                        ),
                        onPressed: () => _delete(contact),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
    ];
  }
}

class _AddCategoryDialog extends StatefulWidget {
  final ContactsRepository repository;

  const _AddCategoryDialog({required this.repository});

  @override
  State<_AddCategoryDialog> createState() => _AddCategoryDialogState();
}

class _AddCategoryDialogState extends State<_AddCategoryDialog> {
  final _controller = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final category = await widget.repository.createCategory(
        _controller.text.trim(),
      );
      if (mounted) Navigator.of(context).pop(category);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e is ApiException
              ? e.message
              : 'Could not add the category.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      actionsOverflowDirection: VerticalDirection.down,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: IconButton(
              tooltip: 'Close add category',
              onPressed: _saving ? null : () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close),
            ),
          ),
          const Text('Add contact category'),
        ],
      ),
      content: Form(
        key: _form,
        child: TextFormField(
          controller: _controller,
          enabled: !_saving,
          maxLength: 50,
          decoration: InputDecoration(
            labelText: 'Category name',
            errorText: _error,
          ),
          validator: (value) =>
              value == null || value.trim().isEmpty ? 'Enter a name.' : null,
          onFieldSubmitted: (_) => _save(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Adding…' : 'Add category'),
        ),
      ],
    ),
  );
}

class _ContactForm extends StatefulWidget {
  final ContactsRepository repository;
  final CommunityContact? contact;

  final List<ContactCategoryInfo> categories;
  final String? initialCategory;

  const _ContactForm({
    required this.repository,
    required this.contact,
    required this.categories,
    this.initialCategory,
  });

  @override
  State<_ContactForm> createState() => _ContactFormState();
}

class _ContactFormState extends State<_ContactForm> {
  static final RegExp _phonePattern = RegExp(r'^[0-9+\-\s()]{3,30}$');

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _phone;
  late final TextEditingController _whatsApp;
  late final TextEditingController _secondary;
  late final TextEditingController _secondaryLabel;
  late final TextEditingController _sortOrder;
  String? _category;
  bool _saving = false;

  bool get _isEdit => widget.contact != null;

  @override
  void initState() {
    super.initState();
    final c = widget.contact;
    _name = TextEditingController(text: c?.name ?? '');
    _description = TextEditingController(text: c?.description ?? '');
    _phone = TextEditingController(text: c?.phoneNumber ?? '');
    _whatsApp = TextEditingController(text: c?.whatsAppNumber ?? '');
    _secondaryLabel = TextEditingController(
      text: c?.secondaryNumberLabel ?? '',
    );
    _secondary = TextEditingController(text: c?.secondaryNumber ?? '');
    _sortOrder = TextEditingController(text: '${c?.sortOrder ?? 1}');
    final preferred = c?.category ?? widget.initialCategory;
    _category = widget.categories.any((item) => item.code == preferred)
        ? preferred
        : c == null
        ? widget.categories.first.code
        : null;
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _phone.dispose();
    _whatsApp.dispose();
    _secondary.dispose();
    _secondaryLabel.dispose();
    _sortOrder.dispose();
    super.dispose();
  }

  String? _optional(TextEditingController controller) {
    final value = controller.text.trim();
    return value.isEmpty ? null : value;
  }

  String? _validatePhone(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return null;
    return _phonePattern.hasMatch(text)
        ? null
        : 'Use only digits, spaces, +, -, and brackets.';
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final contact = CommunityContact(
      id: widget.contact?.id ?? 0,
      category: _category!,
      name: _name.text.trim(),
      description: _optional(_description),
      phoneNumber: _optional(_phone),
      whatsAppNumber: _optional(_whatsApp),
      secondaryNumber: _optional(_secondary),
      secondaryNumberLabel: _optional(_secondaryLabel),
      sortOrder: int.parse(_sortOrder.text.trim()),
    );
    setState(() => _saving = true);
    try {
      if (_isEdit) {
        await widget.repository.update(contact);
      } else {
        await widget.repository.create(contact);
      }
      if (!mounted) return;
      showAdminSuccess(context, '${contact.name} saved.');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) handleAdminError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  InputDecoration _decoration(String label, {String? hint}) => InputDecoration(
    labelText: label,
    hintText: hint,
    border: const OutlineInputBorder(),
    filled: true,
    fillColor: Colors.white,
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: adminBackground,
      appBar: buildAdminAppBar(_isEdit ? 'Edit Contact' : 'New Contact'),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            DropdownButtonFormField<String>(
              initialValue: _category,
              decoration: _decoration('Category'),
              items: [
                for (final c in widget.categories)
                  DropdownMenuItem(value: c.code, child: Text(c.name)),
              ],
              validator: (v) => v == null ? 'Select a category.' : null,
              isExpanded: true,
              onChanged: _saving
                  ? null
                  : (v) => setState(() => _category = v ?? _category),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _name,
              enabled: !_saving,
              maxLength: 100,
              decoration: _decoration('Name', hint: 'Police Dispatch'),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Enter a name.' : null,
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _phone,
              enabled: !_saving,
              keyboardType: TextInputType.phone,
              decoration: _decoration(
                'Phone number (optional)',
                hint: '0311-7773997',
              ),
              validator: _validatePhone,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _secondary,
              enabled: !_saving,
              keyboardType: TextInputType.phone,
              decoration: _decoration('Second number (optional)'),
              validator: _validatePhone,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _secondaryLabel,
              enabled: !_saving,
              maxLength: 40,
              decoration: _decoration(
                'Second number label (optional)',
                hint: 'Office, after hours, etc.',
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _whatsApp,
              enabled: !_saving,
              keyboardType: TextInputType.phone,
              maxLength: 16,
              decoration: _decoration(
                'WhatsApp (optional)',
                hint: '+923001234567',
              ),
              validator: (value) {
                final number = value?.trim() ?? '';
                return number.isEmpty ||
                        RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(number)
                    ? null
                    : 'Use the international format: +923001234567.';
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _description,
              enabled: !_saving,
              maxLength: 200,
              decoration: _decoration(
                'Note (optional)',
                hint: 'Shown when there is no number',
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _sortOrder,
              enabled: !_saving,
              keyboardType: TextInputType.number,
              decoration: _decoration('Display order'),
              validator: (v) {
                final n = int.tryParse(v?.trim() ?? '');
                return (n == null || n < 0 || n > 1000)
                    ? 'Enter a number from 0 to 1000.'
                    : null;
              },
            ),
            const SizedBox(height: 24),
            AdminSaveButton(
              saving: _saving,
              label: 'Save Contact',
              onPressed: _save,
            ),
          ],
        ),
      ),
    );
  }
}

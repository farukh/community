import 'package:flutter/material.dart';
import '../../../core/network/api_client.dart';

class AdminOperatorScreen extends StatefulWidget {
  const AdminOperatorScreen({super.key});
  @override
  State<AdminOperatorScreen> createState() => _AdminOperatorScreenState();
}

class _AdminOperatorScreenState extends State<AdminOperatorScreen> {
  final _api = ApiClient();
  List<Map<String, dynamic>> _items = [];
  bool _busy = true;
  String? _error;
  static const _assignments = {
    'Manager': [''], 'NamazOperator': ['lilly-masjid'],
    'WaterOperator': ['lilly', 'oleander'],
    'FiltrationOperator': ['lilly-a'], 'ShuttleOperator': ['shuttle-1'],
  };
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    try {
      final data = await _api.get('/api/admin/operator-accounts', auth: true) as List;
      if (mounted) setState(() { _items = data.map((x) => Map<String,dynamic>.from(x as Map)).toList(); _busy=false; _error=null; });
    } catch(e) { if(mounted) setState(() { _busy=false; _error=e.toString(); }); }
  }
  Future<void> _edit([Map<String,dynamic>? entry]) async {
    final email = TextEditingController(text: entry?['email'] as String?);
    final password = TextEditingController();
    String role = entry?['role'] as String? ?? 'FiltrationOperator';
    String scope = entry?['scope'] as String? ?? _assignments[role]!.first;
    bool active = entry?['isActive'] as bool? ?? true;
    final data = await showDialog<Map<String,dynamic>>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setDialog)=>AlertDialog(
      title: Text(entry==null?'Create operator':'Manage operator'),
      content: SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:email,enabled:entry==null,decoration:const InputDecoration(labelText:'Email')),
        DropdownButtonFormField<String>(initialValue:role,items:_assignments.keys.map((r)=>DropdownMenuItem(value:r,child:Text(r))).toList(),onChanged:(r)=>setDialog((){role=r!;scope=_assignments[role]!.first;}),decoration:const InputDecoration(labelText:'Role')),
        if (_assignments[role]!.first.isNotEmpty) DropdownButtonFormField<String>(key:ValueKey(role),initialValue:scope,items:_assignments[role]!.map((r)=>DropdownMenuItem(value:r,child:Text(r))).toList(),onChanged:(s)=>setDialog(()=>scope=s!),decoration:const InputDecoration(labelText:'Assigned service')),
        TextField(controller:password,obscureText:true,decoration:InputDecoration(labelText:entry==null?'Password (12+ characters)':'New password (optional)')),
        if(entry!=null) SwitchListTile(title:const Text('Active access'),value:active,onChanged:(v)=>setDialog(()=>active=v)),
        const Text('Share credentials privately with the operator. No email is sent.'),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),FilledButton(onPressed:(){
        if (entry==null && (email.text.trim().isEmpty || password.text.length<12)) return;
        if(password.text.isNotEmpty && password.text.length<12)return;
        Navigator.pop(ctx,{'role':role,'scope':scope,if(entry==null)'email':email.text.trim(),'isActive':active,if(password.text.isNotEmpty)'password':password.text});
      },child:const Text('Save'))],
    )));
    email.dispose(); password.dispose();
    if(data==null)return;
    try{
      if(entry==null){ await _api.post('/api/admin/operator-accounts',auth:true,body:data); }
      else{await _api.put('/api/admin/operator-accounts/${entry['id']}',auth:true,body:data);}
      if(mounted) await _load();
    }catch(e){ if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString()))); }
  }
  Future<void> _audit() async{
    try{
      final data=await _api.get('/api/admin/operator-accounts/audit',auth:true) as List;
      if(!mounted)return;
      await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Recent audit activity'),content:SizedBox(width:460,child:ListView(shrinkWrap:true,children:data.map((x)=>ListTile(title:Text('${x['action']} · ${x['target']}'),subtitle:Text('Account ${x['actorId']} • ${x['createdAtUtc']} UTC'))).toList())),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Close'))]));
    }catch(e){if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
  }
  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Operator accounts'),actions:[IconButton(onPressed:_audit,icon:const Icon(Icons.history),tooltip:'Audit activity')]),floatingActionButton:FloatingActionButton(onPressed:()=>_edit(),tooltip:'Create operator',child:const Icon(Icons.add)),body:_busy?const Center(child:CircularProgressIndicator()):_error!=null?Center(child:TextButton(onPressed:_load,child:Text('$_error · Retry'))):_items.isEmpty?const Center(child:Text('No operator accounts yet. Tap + to create one.')):ListView(children:_items.map((x)=>ListTile(title:Text(x['email'] as String),subtitle:Text('${x['role']} · ${x['scope']} · ${x['isActive']==true?'Active':'Revoked'}'),trailing:const Icon(Icons.edit),onTap:()=>_edit(x))).toList()));
  @override void dispose(){_api.dispose();super.dispose();}
}

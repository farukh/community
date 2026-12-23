import 'package:flutter/material.dart';
import '../../../core/network/api_client.dart';
import '../../water/filtration_readings_card.dart';

class AdminFiltrationScreen extends StatefulWidget {
  const AdminFiltrationScreen({super.key, required this.canPublishLab});
  final bool canPublishLab;
  @override State<AdminFiltrationScreen> createState()=>_AdminFiltrationScreenState();
}
class _AdminFiltrationScreenState extends State<AdminFiltrationScreen> {
  final _api=ApiClient();
  int _revision=0;
  Future<void> _add() async {
    String kind='handheld';
    DateTime measured=DateTime.now();
    final source=TextEditingController(), tds=TextEditingController(), notes=TextEditingController();
    final data=await showDialog<Map<String,dynamic>>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setDialog)=>AlertDialog(
      title:const Text('Record Lilly A filtration test'),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        if(widget.canPublishLab) DropdownButtonFormField<String>(initialValue:kind, items:const [DropdownMenuItem(value:'handheld',child:Text('Handheld TDS')),DropdownMenuItem(value:'lab',child:Text('Lab report summary'))],onChanged:(v)=>setDialog(()=>kind=v!)),
        ListTile(title:Text(measured.toLocal().toString().substring(0,16)),subtitle:const Text('Sample time (device local time)'),trailing:const Icon(Icons.edit),onTap:()async{
          final d=await showDatePicker(context:ctx,initialDate:measured,firstDate:DateTime(2000),lastDate:DateTime.now()); if(d==null||!ctx.mounted)return;
          final t=await showTimePicker(context:ctx,initialTime:TimeOfDay.fromDateTime(measured)); if(t!=null)setDialog(()=>measured=DateTime(d.year,d.month,d.day,t.hour,t.minute));
        }),
        TextField(controller:tds,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:InputDecoration(labelText:kind=='lab'?'TDS ppm (if reported)':'TDS ppm')),
        TextField(controller:source,decoration:InputDecoration(labelText:kind=='lab'?'Lab and report reference':'Meter / source')),
        TextField(controller:notes,maxLines:3,decoration:InputDecoration(labelText:kind=='lab'?'Report findings and scope':'Notes (optional)')),
        const Text('Source, notes and summary are PUBLIC to residents. Do not include private lab records, personal details or identifiers. TDS does not establish drinking-water safety. Only record actual measurements.'),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),FilledButton(onPressed:(){final value=double.tryParse(tds.text); if(source.text.trim().isEmpty ||(kind=='handheld'&&value==null)||(kind=='lab'&&notes.text.trim().isEmpty))return;
        Navigator.pop(ctx,{'kind':kind,'sampleTimeUtc':measured.toUtc().toIso8601String(),'tdsPpm':value,'source':source.text.trim(),'notes':notes.text.trim()});
      },child:const Text('Publish'))],
    )));
    source.dispose();tds.dispose();notes.dispose();
    if(data==null)return;
    try{await _api.post('/api/filtration-readings',body:data,auth:true);if(mounted)setState(()=>_revision++);}
    catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Filtration readings')),floatingActionButton:FloatingActionButton(onPressed:_add,tooltip:'Add reading',child:const Icon(Icons.add)),body:ListView(padding:const EdgeInsets.all(16),children:[FiltrationReadingsCard(key:ValueKey(_revision),canWithdraw:widget.canPublishLab)]));
  @override void dispose(){_api.dispose();super.dispose();}
}

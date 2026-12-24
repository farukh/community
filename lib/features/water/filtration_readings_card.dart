import 'package:flutter/material.dart';
import '../../core/network/api_client.dart';

class FiltrationReadingsCard extends StatefulWidget {
  const FiltrationReadingsCard({super.key, this.canWithdraw=false, this.isActive=true});
  final bool canWithdraw;
  final bool isActive;
  @override State<FiltrationReadingsCard> createState()=>_FiltrationReadingsCardState();
}
class _FiltrationReadingsCardState extends State<FiltrationReadingsCard> {
  final _api=ApiClient();
  List<Map<String,dynamic>>? _values;
  String? _error;
  @override void initState(){super.initState();if(widget.isActive)_load();}
  @override void didUpdateWidget(covariant FiltrationReadingsCard oldWidget){
    super.didUpdateWidget(oldWidget);
    if(widget.isActive && !oldWidget.isActive)_load();
  }
  Future<void> _load()async{
    try{final items=await _api.get('/api/filtration-readings') as List;
      if(mounted)setState((){_values=items.map((x)=>Map<String,dynamic>.from(x as Map)).toList();_error=null;});}
    catch(_){if(mounted)setState(()=>_error='Readings unavailable. Connect and retry.');}
  }
  Widget _reading(Map<String,dynamic> x){
    final sample=DateTime.tryParse('${x['sampleTimeUtc']}Z')??DateTime.tryParse('${x['sampleTimeUtc']}');
    final age=sample==null?null:DateTime.now().difference(sample);
    return ListTile(contentPadding:EdgeInsets.zero,title:Text(x['kind']=='lab'?'Lab report summary':'Handheld TDS · ${x['tdsPpm']} ppm'),subtitle:Text('${sample?.toUtc().add(const Duration(hours:5)).toString().substring(0,16)??'Unknown time'} PKT${age!=null&&age.inDays>=7?' · Older reading':''}\nSource: ${x['source']}${x['notes']?.toString().isNotEmpty==true?'\n${x['notes']}':''}'),trailing:widget.canWithdraw?IconButton(icon:const Icon(Icons.delete_outline),tooltip:'Withdraw reading',onPressed:()async{
      final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Withdraw this reading?'),content:const Text('It will no longer be shown to residents. The audit event is retained.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Withdraw'))]));
      if(ok!=true)return;try{await _api.delete('/api/filtration-readings/${x['id']}',auth:true);await _load();}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
    }):null);
  }
  @override Widget build(BuildContext context){
    final values=_values;
    return Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('Water quality · Latest tests (Lilly A)',style:Theme.of(context).textTheme.titleMedium),
      if(_error!=null) TextButton(onPressed:_load,child:Text(_error!)),
      if(values==null&&_error==null)const LinearProgressIndicator(),
      if(values!=null&&values.isEmpty)const Text('No verified water test or TDS readings published yet.'),
      if(values!=null&&values.isNotEmpty)...[
        for(final kind in ['handheld','lab']) if(values.any((x)=>x['kind']==kind)) _reading(values.firstWhere((x)=>x['kind']==kind)),
        if(values.length>1)ExpansionTile(title:const Text('Reading history'),children:values.map(_reading).toList()),
      ],
      const Text('A handheld TDS reading alone cannot establish drinking-water safety. Lab summaries describe the tested sample and scope.',style:TextStyle(fontSize:12)),
    ])));
  }
  @override void dispose(){_api.dispose();super.dispose();}
}

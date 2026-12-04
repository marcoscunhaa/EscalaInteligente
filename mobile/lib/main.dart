import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart' as pdf;
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'data/local_database.dart';
import 'domain/schedule_engine.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const EscalaApp());
}

class EscalaApp extends StatelessWidget {
  const EscalaApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Escala Inteligente',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF24466B)), scaffoldBackgroundColor: const Color(0xFFF4F6FA)),
    home: const HomePage(),
  );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int tab = 0;
  bool loading = true;
  DateTime selectedDate = DateTime.now();
  List<Map<String,Object?>> employees = [];
  List<Map<String,Object?>> assignments = [];
  Set<int> openDays = {0,1,2,3,4,5,6};
  String? dataPath;
  static const dayNames = ['Seg','Ter','Qua','Qui','Sex','Sáb','Dom'];
  DateTime get monday => ScheduleEngine.mondayOf(selectedDate);
  List<DateTime> get week => List.generate(7,(i)=>monday.add(Duration(days:i)));
  String iso(DateTime d)=>ScheduleEngine.iso(d);

  @override
  void initState(){super.initState();loadData();}

  Future<void> loadData() async {
    final db=await LocalDatabase.instance.database;
    final people=await db.query('employees',where:'active=1',orderBy:'store,name');
    final rows=await db.query('assignments');
    final settings=await db.query('settings',where:'id=1');
    if(!mounted)return;
    setState((){
      employees=people;
      assignments=rows;
      openDays=(jsonDecode(settings.first['open_days'] as String) as List).cast<int>().toSet();
      dataPath=LocalDatabase.instance.dataDirectory;
      loading=false;
    });
  }

  void message(String value)=>ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(value)));
  Future<void> refresh() async {
    final db=await LocalDatabase.instance.database;
    final people=await db.query('employees',where:'active=1',orderBy:'store,name');
    final rows=await db.query('assignments');
    if(mounted)setState(() { employees=people; assignments=rows; });
  }

  Future<void> employeeForm([Map<String,Object?>? employee]) async {
    final name=TextEditingController(text:employee?['name'] as String? ?? '');
    final role=TextEditingController(text:employee?['role'] as String? ?? '');
    final store=TextEditingController(text:employee?['store'] as String? ?? '');
    final s1=TextEditingController(text:employee?['shift1_start'] as String? ?? '08:00');
    final e1=TextEditingController(text:employee?['shift1_end'] as String? ?? '12:00');
    final s2=TextEditingController(text:employee?['shift2_start'] as String? ?? '15:00');
    final e2=TextEditingController(text:employee?['shift2_end'] as String? ?? '19:00');
    final target=TextEditingController(text:(employee?['target_hours'] ?? 42).toString());
    bool second=employee?['shift2_start']!=null;
    final form=GlobalKey<FormState>();
    await showModalBottomSheet<void>(context:context,isScrollControlled:true,showDragHandle:true,builder:(ctx)=>StatefulBuilder(builder:(ctx,refreshSheet)=>Padding(
      padding:EdgeInsets.fromLTRB(20,12,20,MediaQuery.of(ctx).viewInsets.bottom+24),
      child:Form(key:form,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text(employee==null?'Novo funcionário':'Editar funcionário',style:Theme.of(ctx).textTheme.headlineSmall),
        const SizedBox(height:16),
        field(name,'Nome completo'),field(role,'Função'),field(store,'Loja'),
        Row(children:[Expanded(child:field(s1,'Entrada 1')),const SizedBox(width:8),Expanded(child:field(e1,'Saída 1'))]),
        SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Possui segundo período?'),value:second,onChanged:(v)=>refreshSheet(()=>second=v)),
        if(second)Row(children:[Expanded(child:field(s2,'Entrada 2')),const SizedBox(width:8),Expanded(child:field(e2,'Saída 2'))]),
        field(target,'Meta semanal (horas)',number:true),
        const SizedBox(height:12),
        FilledButton(onPressed:()async{
          if(!form.currentState!.validate())return;
          int? mins(String s){final m=RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$').firstMatch(s);return m==null?null:int.parse(m[1]!)*60+int.parse(m[2]!);}
          final a=mins(s1.text),b=mins(e1.text),c=second?mins(s2.text):0,d=second?mins(e2.text):0;
          if(a==null||b==null||b<=a||(second&&(c==null||d==null||d<=c))){message('Confira os horários. Use HH:mm e saída posterior à entrada.');return;}
          final db=await LocalDatabase.instance.database;
          final values={'name':name.text.trim(),'role':role.text.trim(),'store':store.text.trim(),'shift1_start':s1.text,'shift1_end':e1.text,'shift2_start':second?s2.text:null,'shift2_end':second?e2.text:null,'target_hours':double.parse(target.text)};
          if(employee==null){await db.insert('employees',values);}else{await db.update('employees',values,where:'id=?',whereArgs:[employee['id']]);}
          if(ctx.mounted)Navigator.pop(ctx);
          await refresh();
        },child:const Text('Salvar funcionário')),
        const SizedBox(height:8),
      ]))),
    )));
  }

  Widget field(TextEditingController c,String label,{bool number=false})=>Padding(
    padding:const EdgeInsets.only(bottom:10),
    child:TextFormField(controller:c,keyboardType:number?const TextInputType.numberWithOptions(decimal:true):TextInputType.text,decoration:InputDecoration(labelText:label),validator:(v){
      if(v==null||v.trim().isEmpty)return 'Obrigatório';
      if(number&&(double.tryParse(v)==null||double.parse(v)<=0))return 'Valor inválido';
      return null;
    }),
  );

  Future<void> generate() async {
    try{
      final db=await LocalDatabase.instance.database;
      final warnings=await ScheduleEngine.generate(db,monday,openDays);
      await refresh();
      message(warnings.isEmpty?'Escala 5×2 gerada.':warnings.join(' | '));
    }catch(e){message(e.toString());}
  }

  Future<void> swap() async {
    if(employees.length<2){message('Cadastre pelo menos dois funcionários.');return;}
    int a=employees.first['id'] as int,b=employees.last['id'] as int,day=0;
    await showDialog<void>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setDialog)=>AlertDialog(
      title:const Text('Trocar trabalho / folga'),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        DropdownButtonFormField<int>(value:a,decoration:const InputDecoration(labelText:'Funcionário A'),items:employees.map((e)=>DropdownMenuItem(value:e['id'] as int,child:Text(e['name'] as String))).toList(),onChanged:(v)=>setDialog(()=>a=v!)),
        DropdownButtonFormField<int>(value:b,decoration:const InputDecoration(labelText:'Funcionário B'),items:employees.map((e)=>DropdownMenuItem(value:e['id'] as int,child:Text(e['name'] as String))).toList(),onChanged:(v)=>setDialog(()=>b=v!)),
        DropdownButtonFormField<int>(value:day,decoration:const InputDecoration(labelText:'Dia'),items:List.generate(7,(i)=>DropdownMenuItem(value:i,child:Text(dayNames[i]+' '+week[i].day.toString()+'/'+week[i].month.toString()))),onChanged:(v)=>setDialog(()=>day=v!)),
      ]),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancelar')),FilledButton(onPressed:()async{
        final db=await LocalDatabase.instance.database;
        final result=await ScheduleEngine.swap(db,a,b,week[day]);
        if(ctx.mounted)Navigator.pop(ctx);
        if(result!=null){message(result);}else{await refresh();message('Troca aplicada e validada.');}
      },child:const Text('Validar troca'))],
    )));
  }

  Future<void> exportPdf() async {
    if(assignments.isEmpty){message('Gere uma escala antes de exportar.');return;}
    final doc=pw.Document();
    final rows=<List<String>>[['Funcionário','Loja',...dayNames,'Horas']];
    for(final e in employees){
      var hours=0.0;
      final cells=<String>[];
      for(final d in week){
        final matches=assignments.where((a)=>a['employee_id']==e['id']&&a['work_date']==iso(d));
        final row=matches.isEmpty?null:matches.first;
        final worked=row?['worked']==1;
        cells.add(row==null?'—':worked?'Trabalho':'Folga');
        if(worked){
          int mins(Object? a,Object? b){if(a==null||b==null)return 0;int m(String s)=>int.parse(s.substring(0,2))*60+int.parse(s.substring(3,5));return m(b as String)-m(a as String);}
          hours+=(mins(e['shift1_start'],e['shift1_end'])+mins(e['shift2_start'],e['shift2_end']))/60;
        }
      }
      rows.add([e['name'] as String,e['store'] as String,...cells,hours.toStringAsFixed(1)+'h']);
    }
    doc.addPage(pw.MultiPage(build:(ctx)=>[
      pw.Header(level:0,child:pw.Text('ESCALA SEMANAL')),
      pw.Text(iso(week.first)+' a '+iso(week.last)),
      pw.SizedBox(height:16),
      pw.Table.fromTextArray(data:rows,headerDecoration:pw.BoxDecoration(color:pdf.PdfColor(0.12,0.22,0.34)),headerStyle:pw.TextStyle(color:pdf.PdfColors.white,fontWeight:pw.FontWeight.bold),cellStyle:const pw.TextStyle(fontSize:8)),
      pw.SizedBox(height:12),
      pw.Text('Documento gerado pelo Escala Inteligente. Confira as regras aplicáveis antes de publicar.'),
    ]));
    await Printing.layoutPdf(onLayout:(format)=>doc.save());
  }

  Future<void> saveDays() async {
    final db=await LocalDatabase.instance.database;
    await db.update('settings',{'open_days':jsonEncode(openDays.toList()..sort())},where:'id=1');
    message('Dias de funcionamento salvos.');
  }

  @override
  Widget build(BuildContext context){
    if(loading)return const Scaffold(body:Center(child:CircularProgressIndicator()));
    final pages=[employeesPage(),schedulePage(),settingsPage()];
    return Scaffold(
      appBar:AppBar(title:const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('ESCALA',style:TextStyle(fontWeight:FontWeight.w900,letterSpacing:2)),Text('GESTÃO DE JORNADAS · 5×2',style:TextStyle(fontSize:10,letterSpacing:1))])),
      body:SafeArea(child:IndexedStack(index:tab,children:pages)),
      bottomNavigationBar:NavigationBar(selectedIndex:tab,onDestinationSelected:(v)=>setState(()=>tab=v),destinations:const[
        NavigationDestination(icon:Icon(Icons.groups_outlined),label:'Equipe'),
        NavigationDestination(icon:Icon(Icons.calendar_month_outlined),label:'Escala'),
        NavigationDestination(icon:Icon(Icons.tune),label:'Ajustes'),
      ]),
    );
  }

  Widget employeesPage()=>RefreshIndicator(onRefresh:refresh,child:ListView(padding:const EdgeInsets.all(16),children:[
    Row(children:[Expanded(child:Text('Funcionários',style:Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight:FontWeight.bold))),FilledButton.icon(onPressed:()=>employeeForm(),icon:const Icon(Icons.add),label:const Text('Adicionar'))]),
    const SizedBox(height:8),Text(employees.length.toString()+' funcionário(s) ativo(s)'),
    const SizedBox(height:12),
    if(employees.isEmpty)const Text('Sua equipe aparecerá aqui. Cadastre o primeiro funcionário.'),
    ...employees.map((e)=>Card(child:ListTile(isThreeLine:true,leading:CircleAvatar(child:Text((e['name'] as String).substring(0,1).toUpperCase())),title:Text(e['name'] as String,style:const TextStyle(fontWeight:FontWeight.bold)),subtitle:Text((e['role'] as String)+' · '+(e['store'] as String)+'\n'+(e['shift1_start'] as String)+'–'+(e['shift1_end'] as String)+' · Meta '+(e['target_hours'] as num).toStringAsFixed(0)+'h/sem'),trailing:PopupMenuButton<String>(onSelected:(v)async{if(v=='edit'){await employeeForm(e);}else{final db=await LocalDatabase.instance.database;await db.update('employees',{'active':0},where:'id=?',whereArgs:[e['id']]);await refresh();}},itemBuilder:(_)=>const[PopupMenuItem(value:'edit',child:Text('Editar')),PopupMenuItem(value:'delete',child:Text('Excluir'))])))),
  ]));

  Widget schedulePage()=>ListView(padding:const EdgeInsets.all(16),children:[
    Text('Escala semanal',style:Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight:FontWeight.bold)),
    Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(children:[
      Row(children:[IconButton(onPressed:()=>setState(()=>selectedDate=selectedDate.subtract(const Duration(days:7))),icon:const Icon(Icons.chevron_left)),Expanded(child:Text(iso(week.first)+' — '+iso(week.last),textAlign:TextAlign.center)),IconButton(onPressed:()=>setState(()=>selectedDate=selectedDate.add(const Duration(days:7))),icon:const Icon(Icons.chevron_right))]),
      SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:generate,icon:const Icon(Icons.auto_awesome),label:const Text('Gerar escala 5×2'))),
      const SizedBox(height:8),SizedBox(width:double.infinity,child:OutlinedButton.icon(onPressed:swap,icon:const Icon(Icons.swap_horiz),label:const Text('Trocar trabalho / folga'))),
      const SizedBox(height:8),SizedBox(width:double.infinity,child:OutlinedButton.icon(onPressed:exportPdf,icon:const Icon(Icons.picture_as_pdf_outlined),label:const Text('Exportar PDF'))),
    ]))),
    const SizedBox(height:12),
    ...employees.map((e){
      final days=week.map((d)=>assignments.where((a)=>a['employee_id']==e['id']&&a['work_date']==iso(d)).map((a)=>a['worked']).firstOrNull).toList();
      final count=days.where((v)=>v==1).length;
      return Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text((e['name'] as String)+' · '+(e['store'] as String),style:const TextStyle(fontWeight:FontWeight.bold)),
        const SizedBox(height:8),
        Row(children:List.generate(7,(i)=>Expanded(child:Padding(padding:const EdgeInsets.symmetric(horizontal:2),child:Column(children:[
          Text(dayNames[i],style:const TextStyle(fontSize:10,color:Colors.blueGrey)),
          const SizedBox(height:4),
          Container(width:double.infinity,padding:const EdgeInsets.symmetric(vertical:9),decoration:BoxDecoration(color:days[i]==1?const Color(0xFFE2F3EB):days[i]==0?const Color(0xFFEDEBFA):const Color(0xFFF0F2F5),borderRadius:BorderRadius.circular(8)),child:Icon(days[i]==1?Icons.work_outline:days[i]==0?Icons.hotel_outlined:Icons.remove,size:16)),
        ]))))),
        const SizedBox(height:8),Text(count.toString()+'/5 dias de trabalho'),
      ])));
    }),
  ]);

  Widget settingsPage()=>ListView(padding:const EdgeInsets.all(16),children:[
    Text('Configurações',style:Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight:FontWeight.bold)),
    Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text('Dias de funcionamento',style:TextStyle(fontWeight:FontWeight.bold,fontSize:17)),
      const Text('A loja precisa funcionar em pelo menos cinco dias.'),
      ...List.generate(7,(i)=>CheckboxListTile(contentPadding:EdgeInsets.zero,title:Text(['Segunda','Terça','Quarta','Quinta','Sexta','Sábado','Domingo'][i]),value:openDays.contains(i),onChanged:(v)=>setState(()=>v==true?openDays.add(i):openDays.remove(i)))),
      FilledButton(onPressed:openDays.length<5?null:saveDays,child:const Text('Salvar funcionamento')),
    ]))),
    Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text('Armazenamento local',style:TextStyle(fontWeight:FontWeight.bold,fontSize:17)),
      const Text('Cadastros e escalas ficam neste aparelho. Não há sincronização em nuvem. A desinstalação pode apagar os dados.'),
      const SizedBox(height:8),SelectableText(dataPath??'Preparando pasta local…',style:const TextStyle(fontSize:11,color:Colors.blueGrey)),
    ]))),
    const Card(child:Padding(padding:EdgeInsets.all(16),child:Text('A meta semanal é configurável por funcionário. O sistema não substitui a conferência de convenções coletivas, intervalos legais, descanso entre jornadas, domingos, feriados ou regras específicas da categoria.'))),
  ]);
}

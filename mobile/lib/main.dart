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
    title: 'Jornada 5x2',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF5B4BDB)).copyWith(
        primary: const Color(0xFF5145CD), secondary: const Color(0xFF00A6A6),
        tertiary: const Color(0xFFFFA62B), surface: Colors.white,
      ),
      scaffoldBackgroundColor: const Color(0xFFF5F6FC),
      appBarTheme: const AppBarTheme(backgroundColor: Color(0xFFF5F6FC), foregroundColor: Color(0xFF192044), elevation: 0),
      cardTheme: CardThemeData(color: Colors.white, elevation: 0, margin: const EdgeInsets.only(bottom: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: Color(0xFFE9EAF4)))),
      inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: const Color(0xFFF6F7FC),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFE8EAF4))),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFF5B4BDB), width: 1.5)),
      ),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(backgroundColor: const Color(0xFF5145CD), foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700))),
      outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF5145CD),
        side: const BorderSide(color: Color(0xFFD9D7F7)), padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)), textStyle: const TextStyle(fontWeight: FontWeight.w700))),
      navigationBarTheme: NavigationBarThemeData(backgroundColor: Colors.white, indicatorColor: const Color(0xFFE9E7FF), elevation: 8,
        labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(fontSize: 12,
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w500,
          color: states.contains(WidgetState.selected) ? const Color(0xFF5145CD) : const Color(0xFF7D829B)))),
    ),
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
  Set<int> priorityDays = {};
  int targetHours = 42;
  int minStaffPerDay = 1;
  List<Map<String,Object?>> swapLogs = [];
  String? dataPath;
  static const dayNames = ['Seg','Ter','Qua','Qui','Sex','Sáb','Dom'];
  DateTime get monday => ScheduleEngine.mondayOf(selectedDate);
  List<DateTime> get week => List.generate(7,(i)=>monday.add(Duration(days:i)));
  String iso(DateTime d)=>ScheduleEngine.iso(d);
  String dateLabel(DateTime d)=>'${d.day.toString().padLeft(2,'0')}.${d.month.toString().padLeft(2,'0')}.${d.year}';

  @override
  void initState(){super.initState();loadData();}

  Future<void> loadData() async {
    final db=await LocalDatabase.instance.database;
    final settings=await db.query('settings',where:'id=1');
    final selectedTarget=(settings.first['target_hours'] as num).toInt()==40?40:42;
    await db.update('employees',{'target_hours':selectedTarget.toDouble()});
    final people=await db.query('employees',where:'active=1',orderBy:'store,name');
    final rows=await db.query('assignments');
    if(!mounted)return;
    setState((){
      employees=people;
      assignments=rows;
      targetHours=selectedTarget;
      minStaffPerDay=(settings.first['min_staff_per_day'] as num?)?.toInt() ?? 1;
      openDays=(jsonDecode(settings.first['open_days'] as String) as List).cast<int>().toSet();
      priorityDays=(jsonDecode(settings.first['priority_days'] as String) as List).cast<int>().toSet();
      dataPath=LocalDatabase.instance.dataDirectory;
      loading=false;
    });
    await loadSwapLogs();
  }

  Future<void> loadSwapLogs() async {
    final db=await LocalDatabase.instance.database;
    final rows=await db.rawQuery('SELECT s.*, a.name AS employee_a_name, b.name AS employee_b_name FROM swap_logs s LEFT JOIN employees a ON a.id=s.employee_a_id LEFT JOIN employees b ON b.id=s.employee_b_id ORDER BY s.created_at DESC');
    if(mounted)setState(()=>swapLogs=rows);
  }

  void message(String value)=>ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(value)));
  Future<void> refresh() async {
    final db=await LocalDatabase.instance.database;
    final settings=await db.query('settings',where:'id=1');
    final selectedTarget=(settings.first['target_hours'] as num).toInt()==40?40:42;
    final people=await db.query('employees',where:'active=1',orderBy:'store,name');
    final rows=await db.query('assignments');
    final minStaff=(settings.first['min_staff_per_day'] as num?)?.toInt() ?? 1;
    if(mounted)setState(() { employees=people; assignments=rows; targetHours=selectedTarget; minStaffPerDay=minStaff; });
    await loadSwapLogs();
  }

  Future<void> employeeForm([Map<String,Object?>? employee]) async {
    final name=TextEditingController(text:employee?['name'] as String? ?? '');
    final role=TextEditingController(text:employee?['role'] as String? ?? '');
    final store=TextEditingController(text:employee?['store'] as String? ?? '');
    final s1=TextEditingController(text:employee?['shift1_start'] as String? ?? '08:00');
    final e1=TextEditingController(text:employee?['shift1_end'] as String? ?? '12:00');
    final s2=TextEditingController(text:employee?['shift2_start'] as String? ?? '15:00');
    final e2=TextEditingController(text:employee?['shift2_end'] as String? ?? '19:00');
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
        Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:const Color(0xFFEDEBFF),borderRadius:BorderRadius.circular(13)),child:Row(children:[const Icon(Icons.timelapse_rounded,color:Color(0xFF5145CD)),const SizedBox(width:9),Expanded(child:Text('Carga horária da equipe: $targetHours horas por semana. Ajuste em Preferências.',style:const TextStyle(fontSize:12,fontWeight:FontWeight.w700,color:Color(0xFF5145CD))))])),
        const SizedBox(height:12),
        FilledButton(onPressed:()async{
          if(!form.currentState!.validate())return;
          int? mins(String s){final m=RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$').firstMatch(s);return m==null?null:int.parse(m[1]!)*60+int.parse(m[2]!);}
          final a=mins(s1.text),b=mins(e1.text),c=second?mins(s2.text):0,d=second?mins(e2.text):0;
          if(a==null||b==null||b<=a||(second&&(c==null||d==null||d<=c||c<b))){message('Confira os horários. Use HH:mm e saída posterior à entrada.');return;}
          final db=await LocalDatabase.instance.database;
          final values={'name':name.text.trim(),'role':role.text.trim(),'store':store.text.trim(),'shift1_start':s1.text,'shift1_end':e1.text,'shift2_start':second?s2.text:null,'shift2_end':second?e2.text:null,'target_hours':targetHours.toDouble()};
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
      final warnings=await ScheduleEngine.generate(db,monday,openDays,priorityDays:priorityDays,minStaffPerDay:minStaffPerDay);
      await refresh();
      message(warnings.isEmpty?'Escala 5×2 gerada.':warnings.join(' | '));
    }catch(e){message(e.toString());}
  }

  Future<void> swap() async {
    if(employees.length<2){message('Cadastre pelo menos dois funcionários.');return;}
    int a=employees.first['id'] as int,b=employees.last['id'] as int,day=0;
    final reason=TextEditingController();
    await showDialog<void>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setDialog)=>AlertDialog(
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(24)),
      title:const Row(children:[Icon(Icons.swap_horiz_rounded,color:Color(0xFF5145CD)),SizedBox(width:9),Text('Registrar troca')]),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        const Text('Escolha duas pessoas da mesma loja. Uma deve estar escalada para trabalhar e a outra de folga.',style:TextStyle(fontSize:12,color:Color(0xFF737993),height:1.4)),
        const SizedBox(height:10),
        DropdownButtonFormField<int>(value:a,decoration:const InputDecoration(labelText:'Funcionário A'),items:employees.map((e)=>DropdownMenuItem(value:e['id'] as int,child:Text(e['name'] as String))).toList(),onChanged:(v)=>setDialog(()=>a=v!)),
        const SizedBox(height:8),
        DropdownButtonFormField<int>(value:b,decoration:const InputDecoration(labelText:'Funcionário B'),items:employees.map((e)=>DropdownMenuItem(value:e['id'] as int,child:Text(e['name'] as String))).toList(),onChanged:(v)=>setDialog(()=>b=v!)),
        const SizedBox(height:8),
        DropdownButtonFormField<int>(value:day,decoration:const InputDecoration(labelText:'Data da troca'),items:List.generate(7,(i)=>DropdownMenuItem(value:i,child:Text(dayNames[i]+' · '+dateLabel(week[i])))),onChanged:(v)=>setDialog(()=>day=v!)),
        const SizedBox(height:12),
        TextField(controller:reason,minLines:2,maxLines:4,decoration:const InputDecoration(labelText:'Motivo da troca *',hintText:'Ex.: compromisso pessoal, consulta, evento familiar…',alignLabelWithHint:true)),
      ])),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancelar')),
        FilledButton.icon(onPressed:()async{
          if(a==b){message('Escolha dois funcionários diferentes.');return;}
          if(reason.text.trim().length<4){message('Informe o motivo da troca.');return;}
          final db=await LocalDatabase.instance.database;
          final result=await ScheduleEngine.swap(db,a,b,week[day]);
          if(result!=null){if(ctx.mounted)Navigator.pop(ctx);message(result);return;}
          await db.insert('swap_logs',{
            'employee_a_id':a,'employee_b_id':b,'work_date':iso(week[day]),
            'reason':reason.text.trim(),'created_at':DateTime.now().toIso8601String(),
          });
          if(ctx.mounted)Navigator.pop(ctx);
          await refresh();
          message('Troca validada e registrada no histórico.');
        },icon:const Icon(Icons.verified_rounded),label:const Text('Validar e registrar')),
      ],
    )));
    reason.dispose();
  }

  Future<void> showSwapHistory() async {
    await loadSwapLogs();
    if(!mounted)return;
    await showModalBottomSheet<void>(context:context,isScrollControlled:true,showDragHandle:true,builder:(ctx)=>SafeArea(
      child:SizedBox(height:MediaQuery.of(ctx).size.height*.72,child:Padding(
        padding:const EdgeInsets.fromLTRB(18,8,18,20),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('Histórico de trocas',style:TextStyle(fontSize:22,fontWeight:FontWeight.w900,color:Color(0xFF192044))),
          const SizedBox(height:4),
          const Text('Registro das alterações realizadas na escala.',style:TextStyle(fontSize:12,color:Color(0xFF8589A2))),
          const SizedBox(height:14),
          Expanded(child:swapLogs.isEmpty
            ? const Center(child:Column(mainAxisSize:MainAxisSize.min,children:[Icon(Icons.history_rounded,size:42,color:Color(0xFFB5B8CA)),SizedBox(height:10),Text('Nenhuma troca registrada ainda.',style:TextStyle(color:Color(0xFF8589A2))) ]))
            : ListView.separated(itemCount:swapLogs.length,separatorBuilder:(_,__)=>const SizedBox(height:8),itemBuilder:(ctx,i){
                final log=swapLogs[i];
                final date=DateTime.tryParse(log['work_date'] as String? ?? '');
                return Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Row(children:[const Icon(Icons.swap_horiz_rounded,color:Color(0xFF5145CD)),const SizedBox(width:8),Expanded(child:Text(date==null?'Data indisponível':dateLabel(date),style:const TextStyle(fontWeight:FontWeight.w900,color:Color(0xFF192044)))),_tag('VALIDADA',const Color(0xFFE3F7F0),const Color(0xFF008C68))]),
                  const SizedBox(height:8),
                  Text('${log['employee_a_name']??'Funcionário'}  ⇄  ${log['employee_b_name']??'Funcionário'}',style:const TextStyle(fontSize:14,fontWeight:FontWeight.w800,color:Color(0xFF343957))),
                  const SizedBox(height:6),
                  Text('Motivo: ${log['reason']}',style:const TextStyle(fontSize:12,color:Color(0xFF737993),height:1.4)),
                  const SizedBox(height:5),
                  Text('Registrada em ${(DateTime.tryParse(log['created_at'] as String? ?? '')==null)?'—':dateLabel(DateTime.parse(log['created_at'] as String))}',style:const TextStyle(fontSize:10,color:Color(0xFFA2A6B8))),
                ])));
              })),
        ]),
      )),
    ));
  }

  Future<void> exportPdf() async {
    if(assignments.isEmpty){message('Gere uma escala antes de exportar.');return;}
    final doc=pw.Document();
    final rows=<List<String>>[['Funcionário','Função','Loja','Horário',...dayNames,'Horas']];
    for(final e in employees){
      var hours=0.0;
      final cells=<String>[];
      final shift=ScheduleEngine.effectiveShift(e);
      final firstShift='${shift['start1']}-${shift['end1']}';
      final secondShift=shift['start2']==null?'':' / ${shift['start2']}-${shift['end2']}';
      final schedule=firstShift+secondShift;
      for(final d in week){
        final matches=assignments.where((a)=>a['employee_id']==e['id']&&a['work_date']==iso(d));
        final row=matches.isEmpty?null:matches.first;
        final worked=row?['worked']==1;
        cells.add(row==null?'—':worked?'Trabalho':'Folga');
        if(worked){hours+=(shift['daily_minutes'] as int)/60;}
      }
      rows.add([e['name'] as String,e['role'] as String,e['store'] as String,schedule,...cells,hours.toStringAsFixed(1)+'h']);
    }
    doc.addPage(pw.MultiPage(build:(ctx)=>[
      pw.Header(level:0,child:pw.Text('JORNADA 5X2 · ESCALA SEMANAL')),
      pw.Text(dateLabel(week.first)+' a '+dateLabel(week.last)),
      pw.SizedBox(height:16),
      pw.Table.fromTextArray(data:rows,headerDecoration:pw.BoxDecoration(color:pdf.PdfColor(0.12,0.22,0.34)),headerStyle:pw.TextStyle(color:pdf.PdfColors.white,fontWeight:pw.FontWeight.bold),cellStyle:const pw.TextStyle(fontSize:8)),
      pw.SizedBox(height:12),
      pw.Text('Documento gerado pelo Jornada 5x2. Horários exibidos consideram a meta semanal selecionada. Confira as regras aplicáveis antes de publicar.'),
    ]));
    await Printing.layoutPdf(onLayout:(format)=>doc.save());
  }

  Future<void> saveDays() async {
    final db=await LocalDatabase.instance.database;
    await db.update('settings',{'open_days':jsonEncode(openDays.toList()..sort()),'priority_days':jsonEncode(priorityDays.toList()..sort()),'target_hours':targetHours.toDouble(),'min_staff_per_day':minStaffPerDay},where:'id=1');
    await db.update('employees',{'target_hours':targetHours.toDouble()});
    await refresh();
    message('Preferências da escala salvas para toda a equipe.');
  }

  @override
  Widget build(BuildContext context){
    if(loading)return const Scaffold(body:Center(child:CircularProgressIndicator()));
    final pages=[employeesPage(),schedulePage(),settingsPage()];
    return Scaffold(
      appBar: AppBar(toolbarHeight: 78, title: Row(children: [
        Container(width: 44, height: 44, decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFF6557E8), Color(0xFF00A6A6)], begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(15), boxShadow: const [BoxShadow(color: Color(0x225B4BDB), blurRadius: 12, offset: Offset(0, 5))]),
          child: const Icon(Icons.calendar_month_rounded, color: Colors.white, size: 24)),
        const SizedBox(width: 12),
        const Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text('Jornada 5x2', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, letterSpacing: -0.5)),
          SizedBox(height: 2),
          Text('GESTÃO INTELIGENTE DE JORNADAS', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, letterSpacing: 1.05, color: Color(0xFF8589A2))),
        ]),
      ])),
      body:SafeArea(child:IndexedStack(index:tab,children:pages)),
      bottomNavigationBar:NavigationBar(selectedIndex:tab,onDestinationSelected:(v)=>setState(()=>tab=v),destinations:const[
        NavigationDestination(icon:Icon(Icons.groups_outlined),label:'Equipe'),
        NavigationDestination(icon:Icon(Icons.calendar_month_outlined),label:'Escala'),
        NavigationDestination(icon:Icon(Icons.tune),label:'Ajustes'),
      ]),
    );
  }

  Widget _heading(String title, String subtitle, {Widget? action}) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 10, 2, 16),
    child: Row(children: [
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w900, color: Color(0xFF192044), letterSpacing: -0.7)),
        const SizedBox(height: 4),
        Text(subtitle, style: const TextStyle(fontSize: 12, color: Color(0xFF8589A2))),
      ])),
      if (action != null) action,
    ]),
  );

  String roleEmoji(String role) {
    final value=role.toLowerCase();
    if(value.contains('gerent')||value.contains('supervisor'))return '👑';
    if(value.contains('caix'))return '💳';
    if(value.contains('vend'))return '🛍️';
    if(value.contains('estoq')||value.contains('almox'))return '📦';
    if(value.contains('atend'))return '🤝';
    if(value.contains('segur'))return '🛡️';
    return '👤';
  }

  Widget _tag(String text, Color bg, Color fg) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(9)),
    child: Text(text, style: TextStyle(fontSize: 10, color: fg, fontWeight: FontWeight.w800)),
  );

  Widget employeesPage()=>RefreshIndicator(
    color: const Color(0xFF5145CD), onRefresh: refresh,
    child: ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 24), children: [
      _heading('Sua equipe', 'Pessoas, funções e jornadas em um só lugar.',
        action: FilledButton.icon(onPressed: ()=>employeeForm(), icon: const Icon(Icons.add_rounded, size: 18), label: const Text('Adicionar'))),
      Row(children: [
        Expanded(child: _metric(employees.length.toString(), 'PESSOAS ATIVAS', Icons.groups_rounded, const Color(0xFF5145CD))),
        const SizedBox(width: 10),
        Expanded(child: _metric(employees.map((e)=>e['store']).toSet().length.toString(), 'LOJAS', Icons.storefront_rounded, const Color(0xFF00A6A6))),
      ]),
      const SizedBox(height: 18),
      if(employees.isEmpty) Container(padding: const EdgeInsets.all(24), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22), border: Border.all(color: const Color(0xFFE9EAF4))), child: Column(children: [
        const Icon(Icons.group_add_rounded, size: 42, color: Color(0xFF9B95E8)),
        const SizedBox(height: 12),
        const Text('Sua equipe começa aqui', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Color(0xFF192044))),
        const SizedBox(height: 6),
        const Text('Adicione funcionários para organizar as jornadas e montar escalas 5×2.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFF8589A2), height: 1.4)),
        const SizedBox(height: 16),
        FilledButton.icon(onPressed: ()=>employeeForm(), icon: const Icon(Icons.add), label: const Text('Cadastrar primeiro funcionário')),
      ])),
      ...employees.map((e) {
        final name=e['name'] as String;
        return Card(child: Padding(padding: const EdgeInsets.all(14), child: Row(children: [
          Container(width: 48, height: 48, decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFF6557E8), Color(0xFF00A6A6)]), borderRadius: BorderRadius.circular(16)), child: Center(child: Text(roleEmoji(e['role'] as String), style: const TextStyle(fontSize: 22)))),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Color(0xFF192044))),
            const SizedBox(height: 3),
            Text((e['role'] as String)+' · '+(e['store'] as String), style: const TextStyle(fontSize: 11, color: Color(0xFF8589A2))),
            const SizedBox(height: 7),
            Wrap(spacing: 6, children: [
              _tag((e['shift1_start'] as String)+'–'+(e['shift1_end'] as String), const Color(0xFFEDEBFF), const Color(0xFF5145CD)),
              _tag((e['target_hours'] as num).toStringAsFixed(0)+'h/sem', const Color(0xFFE3F7F4), const Color(0xFF008C83)),
            ]),
          ])),
          PopupMenuButton<String>(icon: const Icon(Icons.more_vert_rounded, color: Color(0xFF8589A2)), onSelected:(v)async{
            if(v=='edit'){await employeeForm(e);}else{final db=await LocalDatabase.instance.database;await db.update('employees',{'active':0},where:'id=?',whereArgs:[e['id']]);await refresh();}
          }, itemBuilder:(_)=>const [PopupMenuItem(value:'edit',child:Text('Editar cadastro')),PopupMenuItem(value:'delete',child:Text('Excluir funcionário'))]),
        ])));
      }),
    ]),
  );

  Widget _metric(String value, String label, IconData icon, Color color) => Container(
    padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFFE9EAF4))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(width: 34, height: 34, decoration: BoxDecoration(color: color.withOpacity(.12), borderRadius: BorderRadius.circular(11)), child: Icon(icon, color: color, size: 19)),
      const SizedBox(height: 10),
      Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Color(0xFF192044))),
      Text(label, style: const TextStyle(fontSize: 10, color: Color(0xFF8589A2), fontWeight: FontWeight.w600)),
    ]),
  );

  Widget schedulePage()=>ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 24), children: [
    _heading('Sua escala', 'Planeje a semana com clareza e equilíbrio.'),
    Container(padding: const EdgeInsets.all(18), decoration: BoxDecoration(
      gradient: const LinearGradient(colors: [Color(0xFF5145CD), Color(0xFF7668EA), Color(0xFF00A6A6)], begin: Alignment.topLeft, end: Alignment.bottomRight),
      borderRadius: BorderRadius.circular(25), boxShadow: const [BoxShadow(color: Color(0x245B4BDB), blurRadius: 18, offset: Offset(0, 8))]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children:[const Icon(Icons.calendar_month_rounded,color:Colors.white70,size:18),const SizedBox(width:8),
          const Text('VISÃO SEMANAL',style:TextStyle(color:Colors.white70,fontSize:10,letterSpacing:1.3,fontWeight:FontWeight.w800)),
          const Spacer(),Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:6),decoration:BoxDecoration(color:Colors.white.withOpacity(.17),borderRadius:BorderRadius.circular(20)),child:const Text('5 × 2',style:TextStyle(color:Colors.white,fontSize:11,fontWeight:FontWeight.w900)))]),
        const SizedBox(height:14),
        Row(children:[
          IconButton.filledTonal(style:IconButton.styleFrom(backgroundColor:Colors.white.withOpacity(.16),foregroundColor:Colors.white),onPressed:()=>setState(()=>selectedDate=selectedDate.subtract(const Duration(days:7))),icon:const Icon(Icons.chevron_left_rounded)),
          Expanded(child:Column(children:[
            Text(dateLabel(week.first)+'  —  '+dateLabel(week.last),style:const TextStyle(color:Colors.white,fontSize:16,fontWeight:FontWeight.w900,letterSpacing:.2),textAlign:TextAlign.center),
            const SizedBox(height:3),
            Text('SEMANA DE ${dateLabel(week.first)}',style:const TextStyle(color:Colors.white70,fontSize:9,letterSpacing:1.1,fontWeight:FontWeight.w700)),
          ])),
          IconButton.filledTonal(style:IconButton.styleFrom(backgroundColor:Colors.white.withOpacity(.16),foregroundColor:Colors.white),onPressed:()=>setState(()=>selectedDate=selectedDate.add(const Duration(days:7))),icon:const Icon(Icons.chevron_right_rounded)),
        ]),
        const SizedBox(height:12),
        SizedBox(width:double.infinity,child:FilledButton.icon(style:FilledButton.styleFrom(backgroundColor:Colors.white,foregroundColor:const Color(0xFF5145CD)),onPressed:generate,icon:const Icon(Icons.auto_awesome_rounded),label:const Text('Gerar escala inteligente'))),
      ]),
    ),
    const SizedBox(height:12),
    Row(children:[
      Expanded(child:OutlinedButton.icon(onPressed:swap,icon:const Icon(Icons.swap_horiz_rounded),label:const Text('Trocar folga'))),
      const SizedBox(width:9),
      Expanded(child:OutlinedButton.icon(onPressed:exportPdf,icon:const Icon(Icons.picture_as_pdf_rounded),label:const Text('Exportar PDF'))),
    ]),
    Align(alignment:Alignment.centerRight,child:TextButton.icon(onPressed:showSwapHistory,icon:const Icon(Icons.history_rounded,size:18),label:const Text('Histórico de trocas'))),
    const SizedBox(height:8),
    Row(children:[const Expanded(child:Text('Distribuição da equipe',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900,color:Color(0xFF192044)))),_tag('${employees.length} pessoas',const Color(0xFFEDEBFF),const Color(0xFF5145CD))]),
    const SizedBox(height:4),
    const Text('Horários calculados para a meta semanal selecionada.',style:TextStyle(fontSize:11,color:Color(0xFF8589A2))),
    const SizedBox(height:12),
    if(employees.isEmpty) const Text('Cadastre funcionários na aba Equipe para visualizar a escala.'),
    ...employees.map((e) {
      final days=week.map((d){
        final found=assignments.where((a)=>a['employee_id']==e['id']&&a['work_date']==iso(d)).toList();
        return found.isEmpty?null:found.first['worked'] as int?;
      }).toList();
      final count=days.where((v)=>v==1).length;
      final shift=ScheduleEngine.effectiveShift(e);
      final firstTime='${shift['start1']} – ${shift['end1']}';
      final secondTime=shift['start2']==null?'': '${shift['start2']} – ${shift['end2']}';
      final target=shift['target_hours'] as int;
      final delta=shift['adjustment_minutes'] as int;
      final lunch=shift['lunch_reduction'] as int;
      final extension=shift['end_extension'] as int;
      return Card(child:Padding(padding:const EdgeInsets.all(15),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[
          Container(width:46,height:46,decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF6557E8),Color(0xFF00A6A6)]),borderRadius:BorderRadius.circular(15)),child:Center(child:Text(roleEmoji(e['role'] as String),style:const TextStyle(fontSize:22)))),
          const SizedBox(width:11),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(e['name'] as String,style:const TextStyle(fontWeight:FontWeight.w900,color:Color(0xFF192044),fontSize:15)),
            const SizedBox(height:3),
            Row(children:[const Icon(Icons.work_outline_rounded,size:12,color:Color(0xFF8589A2)),const SizedBox(width:4),Expanded(child:Text(e['role'] as String,style:const TextStyle(color:Color(0xFF737993),fontSize:11))),]),
            const SizedBox(height:2),
            Row(children:[const Icon(Icons.storefront_outlined,size:12,color:Color(0xFF8589A2)),const SizedBox(width:4),Text(e['store'] as String,style:const TextStyle(color:Color(0xFF8589A2),fontSize:10))]),
          ])),
          _tag('$count/5 dias',count==5?const Color(0xFFE3F7F0):const Color(0xFFFFF2DF),count==5?const Color(0xFF008C68):const Color(0xFFB87513)),
        ]),
        const SizedBox(height:14),
        Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:const Color(0xFFF7F7FD),borderRadius:BorderRadius.circular(15)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[const Icon(Icons.schedule_rounded,size:16,color:Color(0xFF5145CD)),const SizedBox(width:6),const Text('JORNADA EFETIVA',style:TextStyle(fontSize:9,letterSpacing:1.05,fontWeight:FontWeight.w900,color:Color(0xFF737993))),const Spacer(),_tag('$target h / semana',const Color(0xFFEDEBFF),const Color(0xFF5145CD))]),
          const SizedBox(height:9),
          Row(children:[const Icon(Icons.wb_sunny_outlined,size:16,color:Color(0xFF5145CD)),const SizedBox(width:7),Text(firstTime,style:const TextStyle(fontSize:13,fontWeight:FontWeight.w800,color:Color(0xFF252B4A)))]),
          if(secondTime.isNotEmpty)Padding(padding:const EdgeInsets.only(top:6),child:Row(children:[const Icon(Icons.restaurant_rounded,size:16,color:Color(0xFF00A6A6)),const SizedBox(width:7),Text(secondTime,style:const TextStyle(fontSize:13,fontWeight:FontWeight.w800,color:Color(0xFF252B4A)))])),
          if(delta!=0)Padding(padding:const EdgeInsets.only(top:8),child:Text(
            lunch>0?'✨ Intervalo reduzido em $lunch min para completar a meta.':extension>0?'✨ Saída estendida em $extension min para completar a meta.':'✓ Horário ajustado para fechar a carga semanal.',
            style:const TextStyle(fontSize:10,color:Color(0xFF008C83),fontWeight:FontWeight.w700))),
        ])),
        const SizedBox(height:13),
        Row(children:List.generate(7,(i)=>Expanded(child:Padding(padding:const EdgeInsets.symmetric(horizontal:2),child:Column(children:[
          Text(dayNames[i],style:const TextStyle(fontSize:9,fontWeight:FontWeight.w800,color:Color(0xFF8589A2))),
          const SizedBox(height:6),
          Container(height:39,decoration:BoxDecoration(
            color:days[i]==1?const Color(0xFFE4E1FF):days[i]==0?const Color(0xFFE1F6F3):const Color(0xFFF0F1F7),
            borderRadius:BorderRadius.circular(11),border:Border.all(color:days[i]==1?const Color(0xFFD5D0FF):days[i]==0?const Color(0xFFC8EBE5):const Color(0xFFE8EAF2))),
            child:Center(child:Icon(days[i]==1?Icons.check_rounded:days[i]==0?Icons.coffee_rounded:Icons.remove_rounded,size:17,color:days[i]==1?const Color(0xFF5145CD):days[i]==0?const Color(0xFF008C83):const Color(0xFFB4B8C8)))),
        ]))))),
        const SizedBox(height:8),
        Row(children:[Container(width:7,height:7,decoration:const BoxDecoration(color:Color(0xFF5145CD),shape:BoxShape.circle)),const SizedBox(width:5),const Text('Trabalho',style:TextStyle(fontSize:10,color:Color(0xFF8589A2))),const SizedBox(width:14),Container(width:7,height:7,decoration:const BoxDecoration(color:Color(0xFF00A6A6),shape:BoxShape.circle)),const SizedBox(width:5),const Text('Folga',style:TextStyle(fontSize:10,color:Color(0xFF8589A2)))]),
      ])));
    }),
  ]);

  Widget settingsPage()=>ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 24), children: [
    _heading('Preferências', 'Ajuste o funcionamento da sua operação.'),
    Card(child:Padding(padding:const EdgeInsets.all(17),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[
        Container(width:40,height:40,decoration:BoxDecoration(color:const Color(0xFFEDEBFF),borderRadius:BorderRadius.circular(13)),child:const Icon(Icons.timelapse_rounded,color:Color(0xFF5145CD))),
        const SizedBox(width:11),
        const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('Carga horária da equipe',style:TextStyle(fontWeight:FontWeight.w900,fontSize:15,color:Color(0xFF192044))),
          Text('A mesma meta será aplicada a todos os funcionários.',style:TextStyle(fontSize:11,color:Color(0xFF8589A2))),
        ])),
      ]),
      const SizedBox(height:12),
      SegmentedButton<int>(
        segments:const [ButtonSegment(value:40,label:Text('40 horas'),icon:Icon(Icons.schedule_rounded)),ButtonSegment(value:42,label:Text('42 horas'),icon:Icon(Icons.bolt_rounded))],
        selected:{targetHours},onSelectionChanged:(v)=>setState(()=>targetHours=v.first),
        style:ButtonStyle(visualDensity:VisualDensity.comfortable),
      ),
      const SizedBox(height:8),
      const Text('O sistema calcula a duração diária e ajusta o retorno do intervalo ou o horário de saída para completar a meta.',style:TextStyle(fontSize:11,color:Color(0xFF737993),height:1.45)),
      const SizedBox(height:8),
      SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:saveDays,icon:const Icon(Icons.save_rounded),label:const Text('Aplicar à equipe'))),
    ]))),
    Card(child: Padding(padding: const EdgeInsets.all(17), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Container(width:40,height:40,decoration:BoxDecoration(color:const Color(0xFFEDEBFF),borderRadius:BorderRadius.circular(13)),child:const Icon(Icons.storefront_rounded,color:Color(0xFF5145CD))),
        const SizedBox(width:11),
        const Expanded(child: Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('Dias de funcionamento',style:TextStyle(fontWeight:FontWeight.w900,fontSize:15,color:Color(0xFF192044))),
          Text('Selecione os dias em que a loja abre.',style:TextStyle(fontSize:11,color:Color(0xFF8589A2))),
        ])),
      ]),
      const SizedBox(height:10),
      ...List.generate(7,(i)=>CheckboxListTile(contentPadding:EdgeInsets.zero,activeColor:const Color(0xFF5145CD),
        title:Text(['Segunda-feira','Terça-feira','Quarta-feira','Quinta-feira','Sexta-feira','Sábado','Domingo'][i],style:const TextStyle(fontSize:13,fontWeight:FontWeight.w600,color:Color(0xFF343957))),
        value:openDays.contains(i),onChanged:(v)=>setState(()=>v==true?openDays.add(i):openDays.remove(i)))),
      const SizedBox(height:5),
      SizedBox(width:double.infinity,child:FilledButton(onPressed:openDays.length<5?null:saveDays,child:const Text('Salvar dias de funcionamento'))),
    ]))),
    Card(child:Padding(padding:const EdgeInsets.all(17),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[
        Container(width:40,height:40,decoration:BoxDecoration(color:const Color(0xFFE1F6F3),borderRadius:BorderRadius.circular(13)),child:const Icon(Icons.groups_2_rounded,color:Color(0xFF008C83))),
        const SizedBox(width:11),
        const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('Equipe mínima por dia',style:TextStyle(fontWeight:FontWeight.w900,fontSize:15,color:Color(0xFF192044))),
          Text('Quantidade mínima de pessoas trabalhando em cada loja nos dias abertos.',style:TextStyle(fontSize:11,color:Color(0xFF8589A2))),
        ])),
      ]),
      const SizedBox(height:12),
      DropdownButtonFormField<int>(
        value:minStaffPerDay,
        decoration:const InputDecoration(labelText:'Funcionários que devem estar trabalhando'),
        items:List.generate(20,(i)=>i+1).map((n)=>DropdownMenuItem(value:n,child:Text('$n ${n==1?'funcionário':'funcionários'}'))).toList(),
        onChanged:(v)=>setState(()=>minStaffPerDay=v??1),
      ),
      const SizedBox(height:8),
      Text('Exemplo: com 3 pessoas na loja e mínimo de 2, apenas 1 poderá folgar por dia. Se alguma loja tiver menos pessoas que o mínimo, a geração será bloqueada.',style:const TextStyle(fontSize:11,color:Color(0xFF737993),height:1.45)),
      const SizedBox(height:8),
      SizedBox(width:double.infinity,child:OutlinedButton.icon(onPressed:saveDays,icon:const Icon(Icons.save_rounded),label:const Text('Salvar equipe mínima'))),
    ]))),
    Card(child:Padding(padding:const EdgeInsets.all(17),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[
        Container(width:40,height:40,decoration:BoxDecoration(color:const Color(0xFFFFF2DF),borderRadius:BorderRadius.circular(13)),child:const Icon(Icons.trending_up_rounded,color:Color(0xFFB87513))),
        const SizedBox(width:11),
        const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('Dias de maior demanda',style:TextStyle(fontWeight:FontWeight.w900,fontSize:15,color:Color(0xFF192044))),
          Text('A escala tenta manter mais pessoas trabalhando nesses dias.',style:TextStyle(fontSize:11,color:Color(0xFF8589A2))),
        ])),
      ]),
      const SizedBox(height:10),
      ...List.generate(7,(i)=>CheckboxListTile(
        contentPadding:EdgeInsets.zero,activeColor:const Color(0xFFB87513),
        title:Text(['Segunda-feira','Terça-feira','Quarta-feira','Quinta-feira','Sexta-feira','Sábado','Domingo'][i],style:const TextStyle(fontSize:13,fontWeight:FontWeight.w600,color:Color(0xFF343957))),
        subtitle:priorityDays.contains(i)?const Text('Dia prioritário — evitar folgas',style:TextStyle(fontSize:10,color:Color(0xFFB87513))):null,
        value:priorityDays.contains(i),onChanged:(v)=>setState(()=>v==true?priorityDays.add(i):priorityDays.remove(i)),
      )),
      const SizedBox(height:5),
      SizedBox(width:double.infinity,child:OutlinedButton.icon(onPressed:saveDays,icon:const Icon(Icons.save_rounded),label:const Text('Salvar prioridades'))),
    ]))),
    Card(child: Padding(padding: const EdgeInsets.all(17), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Container(width:40,height:40,decoration:BoxDecoration(color:const Color(0xFFE1F6F3),borderRadius:BorderRadius.circular(13)),child:const Icon(Icons.phonelink_lock_rounded,color:Color(0xFF008C83))),
        const SizedBox(width:11),
        const Expanded(child: Text('Seus dados, no seu aparelho',style:TextStyle(fontWeight:FontWeight.w900,fontSize:15,color:Color(0xFF192044)))),
      ]),
      const SizedBox(height:10),
      const Text('Cadastros e escalas ficam armazenados localmente. Não há sincronização em nuvem. A desinstalação pode apagar os dados.',style:TextStyle(fontSize:12,color:Color(0xFF737993),height:1.5)),
      const SizedBox(height:10),
      Container(width:double.infinity,padding:const EdgeInsets.all(11),decoration:BoxDecoration(color:const Color(0xFFF5F6FC),borderRadius:BorderRadius.circular(12)),child:SelectableText(dataPath??'Preparando pasta local…',style:const TextStyle(fontSize:10,color:Color(0xFF737993)))),
    ]))),
    Card(child: Padding(padding: const EdgeInsets.all(17), child: Row(crossAxisAlignment:CrossAxisAlignment.start, children: [
      const Icon(Icons.info_outline_rounded,color:Color(0xFFFFA62B),size:21), const SizedBox(width:10),
      const Expanded(child: Text('A carga horária de 40h ou 42h é aplicada igualmente a toda a equipe. O aplicativo é uma ferramenta de organização e não substitui a conferência de convenções coletivas, intervalos legais, descanso entre jornadas, domingos, feriados ou regras específicas da categoria.',style:TextStyle(fontSize:11,color:Color(0xFF737993),height:1.5))),
    ]))),
    const Center(child: Padding(padding:EdgeInsets.only(top:8),child:Text('JORNADA 5X2  ·  VERSÃO MOBILE',style:TextStyle(fontSize:9,letterSpacing:1.1,fontWeight:FontWeight.w800,color:Color(0xFFA2A6B8))))),
  ]);
}

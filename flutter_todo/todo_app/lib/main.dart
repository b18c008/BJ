import 'bj_update/update_button.dart';

import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

String dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String get today => dayKey(DateTime.now());
const green = Color(0xff365d4b);
const pages = ['總覽', '未來誌', '月誌', '日誌', '目標管理', '習慣追蹤', '回顧紀錄'];
const icons = [
  Icons.dashboard_outlined,
  Icons.calendar_month,
  Icons.calendar_today,
  Icons.book_outlined,
  Icons.flag_outlined,
  Icons.check_circle_outline,
  Icons.edit_note,
];
const kinds = {'task': '• 任務', 'event': '○ 事件', 'note': '– 筆記'};

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(JournalApp(prefs: prefs));
}

class JournalApp extends StatelessWidget {
  const JournalApp({super.key, required this.prefs});
  final SharedPreferences prefs;
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: '個人子彈筆記',
    theme: ThemeData(
      useMaterial3: true,
      colorSchemeSeed: green,
      scaffoldBackgroundColor: const Color(0xfff6f5ef),
    ),
    home: Journal(prefs: prefs),
  );
}

class Journal extends StatefulWidget {
  const Journal({super.key, required this.prefs});
  final SharedPreferences prefs;
  @override
  State<Journal> createState() => _JournalState();
}

class _JournalState extends State<Journal> {
  int page = 0;
  DateTime selected = DateTime.now();
  List<Map<String, dynamic>> entries = [];
  String? loadError;
  @override
  void initState() {
    super.initState();
    try {
      final raw = widget.prefs.getString('bullet_journal_v1');
      if (raw != null) {
        entries = (jsonDecode(raw) as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      }
    } catch (_) {
      loadError = '無法讀取舊資料，已暫停儲存以避免覆蓋。';
    }
  }

  Future<void> save() async {
    if (loadError != null) return;
    try {
      final ok = await widget.prefs.setString(
        'bullet_journal_v1',
        jsonEncode(entries),
      );
      if (!ok) throw StateError('save failed');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('儲存失敗，請勿關閉頁面。')));
      }
    }
  }

  void change(VoidCallback action) {
    setState(action);
    save();
  }

  String get date => dayKey(selected);
  String get month => date.substring(0, 7);
  List<Map<String, dynamic>> get daily =>
      entries.where((e) => e['section'] == 3 && e['date'] == date).toList();
  List<Map<String, dynamic>> get visible =>
      entries.where((e) {
          if (e['section'] != page) return false;
          final d = e['date'] as String;
          if (page == 2) return d.startsWith(month);
          if (page == 3 || page == 6) return d == date;
          return true;
        }).toList()
        ..sort((a, b) => (a['date'] as String).compareTo(b['date'] as String));
  Future<void> pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: selected,
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
    );
    if (d != null && mounted) setState(() => selected = d);
  }

  Future<void> edit({Map<String, dynamic>? item, int? section}) async {
    final s = item?['section'] as int? ?? section ?? (page == 0 ? 3 : page);
    final title = TextEditingController(text: item?['title'] as String? ?? '');
    final body = TextEditingController(text: item?['body'] as String? ?? '');
    String kind = item?['kind'] as String? ?? 'task';
    bool important = item?['important'] == true;
    DateTime chosen =
        DateTime.tryParse(item?['date'] as String? ?? date) ?? selected;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, local) => AlertDialog(
          title: Text(item == null ? '新增${pages[s]}紀錄' : '編輯紀錄'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (s <= 3)
                    DropdownButtonFormField<String>(
                      initialValue: kind,
                      decoration: const InputDecoration(labelText: '類型'),
                      items: kinds.entries
                          .map(
                            (e) => DropdownMenuItem(
                              value: e.key,
                              child: Text(e.value),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => local(() => kind = v!),
                    ),
                  TextField(
                    controller: title,
                    autofocus: true,
                    decoration: const InputDecoration(labelText: '標題（必填）'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: body,
                    maxLines: 4,
                    decoration: InputDecoration(
                      labelText: s == 6 ? '今天的收穫、困難與下一步' : '詳細內容（選填）',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  if (s != 5)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.calendar_today),
                      title: Text(dayKey(chosen)),
                      onTap: () async {
                        final d = await showDatePicker(
                          context: ctx,
                          initialDate: chosen,
                          firstDate: DateTime(1900),
                          lastDate: DateTime(2200),
                        );
                        if (d != null && ctx.mounted) local(() => chosen = d);
                      },
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('重要事項'),
                    value: important,
                    onChanged: (v) => local(() => important = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                if (title.text.trim().isEmpty) return;
                Navigator.pop(ctx, {
                  'section': s,
                  'title': title.text.trim(),
                  'body': body.text.trim(),
                  'kind': kind,
                  'date': dayKey(chosen),
                  'important': important,
                  'status': item?['status'] ?? 'open',
                  'progress': item?['progress'] ?? 0,
                  'checks': item?['checks'] ?? <String>[],
                });
              },
              child: const Text('儲存'),
            ),
          ],
        ),
      ),
    );
    title.dispose();
    body.dispose();
    if (result != null && mounted) {
      change(() {
        if (item == null) {
          entries.add(result);
        } else {
          entries[entries.indexOf(item)] = result;
        }
      });
    }
  }

  Future<void> remove(Map<String, dynamic> e) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('刪除紀錄？'),
        content: Text(e['title'] as String),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('刪除'),
          ),
        ],
      ),
    );
    if (yes == true && mounted) change(() => entries.remove(e));
  }

  Future<void> migrate(Map<String, dynamic> e, bool schedule) async {
    final d = await showDatePicker(
      context: context,
      initialDate: selected.add(const Duration(days: 1)),
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
    );
    if (d == null || !mounted) return;
    change(() {
      final copy = Map<String, dynamic>.from(e);
      copy['date'] = dayKey(d);
      copy['section'] = schedule ? 1 : 3;
      copy['status'] = 'open';
      e['status'] = schedule ? 'scheduled' : 'migrated';
      entries.add(copy);
    });
  }

  Widget entryCard(Map<String, dynamic> e) {
    final s = e['section'] as int;
    final kind = e['kind'];
    final status = e['status'];
    final symbol = kind == 'event'
        ? '○'
        : kind == 'note'
        ? '–'
        : status == 'done'
        ? '×'
        : status == 'migrated'
        ? '>'
        : status == 'scheduled'
        ? '<'
        : '•';
    final checks = List<String>.from(e['checks'] as List? ?? []);
    final progress = (e['progress'] as num? ?? 0).toDouble();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: s == 5
                  ? Checkbox(
                      value: checks.contains(date),
                      onChanged: (v) => change(() {
                        if (v == true) {
                          if (!checks.contains(date)) checks.add(date);
                        } else {
                          checks.remove(date);
                        }
                        e['checks'] = checks;
                      }),
                    )
                  : s <= 3
                  ? IconButton(
                      tooltip: kind == 'task' ? '切換完成狀態' : '紀錄類型',
                      onPressed:
                          kind == 'task' &&
                              (status == 'open' || status == 'done')
                          ? () => change(
                              () => e['status'] = status == 'done'
                                  ? 'open'
                                  : 'done',
                            )
                          : null,
                      icon: Text(
                        symbol,
                        style: const TextStyle(fontSize: 27, color: green),
                      ),
                    )
                  : const Icon(Icons.bookmark_outline, color: green),
              title: Text(
                '${e['important'] == true ? '★ ' : ''}${e['title']}',
                style: TextStyle(
                  decoration: s <= 3 && kind == 'task' && status == 'done'
                      ? TextDecoration.lineThrough
                      : null,
                ),
              ),
              subtitle: Text(
                [
                  if (s != 5) e['date'] as String,
                  if ((e['body'] as String).isNotEmpty) e['body'] as String,
                  if (s == 5) '累積打卡 ${checks.length} 天',
                ].join('\n'),
              ),
              trailing: PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'edit') {
                    edit(item: e);
                  } else if (v == 'delete') {
                    remove(e);
                  } else {
                    migrate(e, v == 'schedule');
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('編輯')),
                  if (s <= 3 && kind == 'task' && status == 'open') ...const [
                    PopupMenuItem(value: 'move', child: Text('遷移至日誌')),
                    PopupMenuItem(value: 'schedule', child: Text('排程至未來誌')),
                  ],
                  const PopupMenuItem(value: 'delete', child: Text('刪除')),
                ],
              ),
            ),
            if (s == 4) ...[
              Text('目標進度 ${progress.round()}%'),
              Slider(
                value: progress,
                min: 0,
                max: 100,
                divisions: 20,
                label: '${progress.round()}%',
                onChanged: (v) => setState(() => e['progress'] = v.round()),
                onChangeEnd: (_) => save(),
              ),
            ],
            if (s == 5)
              Wrap(
                spacing: 5,
                children: List.generate(7, (i) {
                  final d = dayKey(selected.subtract(Duration(days: 6 - i)));
                  return Tooltip(
                    message: d,
                    child: CircleAvatar(
                      radius: 15,
                      backgroundColor: checks.contains(d)
                          ? green
                          : Colors.grey.shade200,
                      child: Text(
                        d.substring(8),
                        style: TextStyle(
                          fontSize: 11,
                          color: checks.contains(d)
                              ? Colors.white
                              : Colors.black87,
                        ),
                      ),
                    ),
                  );
                }),
              ),
          ],
        ),
      ),
    );
  }

  Widget stat(String label, String value) => SizedBox(
    width: 155,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label),
            Text(
              value,
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: green,
              ),
            ),
          ],
        ),
      ),
    ),
  );
  Widget dashboard() {
    final tasks = daily.where((e) => e['kind'] == 'task').toList();
    final done = tasks.where((e) => e['status'] == 'done').length;
    final habits = entries.where((e) => e['section'] == 5).toList();
    final checked = habits
        .where((e) => (e['checks'] as List? ?? []).contains(date))
        .length;
    final goals = entries
        .where((e) => e['section'] == 4 && (e['progress'] as num? ?? 0) < 100)
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            stat('當日任務', '${tasks.length}'),
            stat('已完成', '$done'),
            stat('進行中目標', '$goals'),
            stat('習慣打卡', '$checked / ${habits.length}'),
          ],
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('當日任務進度'),
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: tasks.isEmpty ? 0.0 : done / tasks.length,
                ),
                const SizedBox(height: 8),
                Text(
                  '${tasks.isEmpty ? 0 : (done / tasks.length * 100).round()}%',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            const Expanded(
              child: Text(
                '當日快速紀錄',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
            ),
            TextButton.icon(
              onPressed: () => edit(section: 3),
              icon: const Icon(Icons.add),
              label: const Text('新增'),
            ),
          ],
        ),
        if (daily.isEmpty)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Text('尚無紀錄，記下今天的第一筆筆記吧。'),
          ),
        ...daily.map(entryCard),
      ],
    );
  }

  Widget navigation(bool wide) => NavigationRail(
    extended: wide,
    selectedIndex: page,
    onDestinationSelected: (v) => setState(() => page = v),
    backgroundColor: const Color(0xffe7ede4),
    leading: const Padding(
      padding: EdgeInsets.symmetric(vertical: 16),
      child: Icon(Icons.auto_stories, color: green, size: 32),
    ),
    labelType: wide
        ? NavigationRailLabelType.none
        : NavigationRailLabelType.all,
    destinations: List.generate(
      pages.length,
      (i) => NavigationRailDestination(
        icon: Icon(icons[i]),
        label: Text(pages[i]),
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final mobile = c.maxWidth < 700;
      return Scaffold(
        appBar: AppBar(
          title: const Text('BULLET JOURNAL  •  個人子彈筆記'),
          actions: const [BjUpdateButton()],
        ),
        drawer: mobile
            ? Drawer(
                child: SafeArea(
                  child: ListView(
                    children: List.generate(
                      pages.length,
                      (i) => ListTile(
                        leading: Icon(icons[i]),
                        title: Text(pages[i]),
                        selected: page == i,
                        onTap: () {
                          setState(() => page = i);
                          Navigator.pop(context);
                        },
                      ),
                    ),
                  ),
                ),
              )
            : null,
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => edit(),
          icon: const Icon(Icons.add),
          label: const Text('新增紀錄'),
        ),
        body: Row(
          children: [
            if (!mobile) navigation(c.maxWidth >= 1000),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1000),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (loadError != null)
                          Text(
                            loadError!,
                            style: const TextStyle(color: Colors.red),
                          ),
                        Text(
                          pages[page],
                          style: Theme.of(context).textTheme.headlineMedium
                              ?.copyWith(
                                color: green,
                                fontWeight: FontWeight.bold,
                              ),
                        ),
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            IconButton(
                              tooltip: '前一天／月',
                              onPressed: () => setState(
                                () => selected = page == 2
                                    ? DateTime(
                                        selected.year,
                                        selected.month - 1,
                                        1,
                                      )
                                    : selected.subtract(
                                        const Duration(days: 1),
                                      ),
                              ),
                              icon: const Icon(Icons.chevron_left),
                            ),
                            TextButton.icon(
                              onPressed: pickDate,
                              icon: const Icon(Icons.calendar_today),
                              label: Text(page == 2 ? month : date),
                            ),
                            IconButton(
                              tooltip: '後一天／月',
                              onPressed: () => setState(
                                () => selected = page == 2
                                    ? DateTime(
                                        selected.year,
                                        selected.month + 1,
                                        1,
                                      )
                                    : selected.add(const Duration(days: 1)),
                              ),
                              icon: const Icon(Icons.chevron_right),
                            ),
                            TextButton(
                              onPressed: () =>
                                  setState(() => selected = DateTime.now()),
                              child: const Text('今天'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (page == 0)
                          dashboard()
                        else ...[
                          Text(
                            [
                              '',
                              '記錄未來的計畫與事件（全部日期）',
                              '整理選定月份的目標與事項',
                              '以快速符號記錄選定日期',
                              '追蹤長期目標與完成百分比',
                              '選擇日期並打卡，顯示最近七天',
                              '記錄當天的反思與收穫',
                            ][page],
                          ),
                          const SizedBox(height: 12),
                          if (visible.isEmpty)
                            const Card(
                              child: Padding(
                                padding: EdgeInsets.all(24),
                                child: Text('尚無紀錄，按右下角新增。'),
                              ),
                            ),
                          ...visible.map(entryCard),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

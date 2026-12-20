import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

import 'data/app_update_repository.dart';
import 'data/vet_database.dart';
import 'features/agenda/agenda_screen.dart';
import 'features/assistant/local_assistant_sheet.dart';
import 'features/home/home_dashboard_screen.dart';
import 'features/records/records_screen.dart';
import 'features/reproduction/reproduction_screen.dart';
import 'platform/app_reload.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) {
    databaseFactory = databaseFactoryFfiWeb;
  }
  runApp(VeterinarioApp(database: VetDatabase.open()));
}

class VeterinarioApp extends StatelessWidget {
  const VeterinarioApp({required this.database, super.key});

  final Future<Database> database;

  @override
  Widget build(BuildContext context) {
    const forest = Color(0xFF14532D);
    return MaterialApp(
      title: 'VetPro',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: forest,
          primary: forest,
          secondary: const Color(0xFF16A34A),
          surface: Colors.white,
        ),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF7FAF7),
        navigationBarTheme: const NavigationBarThemeData(
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        ),
      ),
      home: FutureBuilder<Database>(
        future: database,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _DatabaseError(error: snapshot.error.toString());
          }
          if (!snapshot.hasData) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          return HomeShell(database: snapshot.data!);
        },
      ),
    );
  }
}

class _DatabaseError extends StatelessWidget {
  const _DatabaseError({required this.error});

  final String error;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.storage_rounded, size: 48),
              const SizedBox(height: 12),
              const Text(
                'Não foi possível abrir o banco local.',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(error, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({required this.database, super.key});

  final Database database;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _selectedIndex = 0;
  late final AppUpdateRepository _appUpdates;
  Timer? _updateCheckTimer;
  bool _checkingForUpdate = false;
  bool _updateAvailable = false;

  static const _pages = <_HomePageData>[
    _HomePageData(
      title: 'Início',
      icon: Icons.today_rounded,
      message: 'Sua rotina do curral aparecerá aqui.',
      detail: 'Cadastre uma fazenda para começar a organizar seus atendimentos.',
    ),
    _HomePageData(
      title: 'Animais',
      icon: Icons.pets_rounded,
      message: 'Nenhum animal cadastrado ainda.',
      detail: 'Os animais serão organizados por fazenda, brinco, lote e situação.',
    ),
    _HomePageData(
      title: 'Reprodução',
      icon: Icons.autorenew_rounded,
      message: 'Protocolos e diagnósticos em um só lugar.',
      detail: 'As etapas D0, D8 e D10 serão calculadas com datas configuráveis.',
    ),
    _HomePageData(
      title: 'Agenda',
      icon: Icons.calendar_month_rounded,
      message: 'Sua agenda está pronta para receber atividades.',
      detail: 'Etapas reprodutivas e atendimentos serão reunidos por data e fazenda.',
    ),
    _HomePageData(
      title: 'Mais',
      icon: Icons.grid_view_rounded,
      message: 'Ferramentas do Veterinário',
      detail: 'Perfil, fazendas, saúde e estoque; relatórios seguem em desenvolvimento.',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _appUpdates = AppUpdateRepository();
    WidgetsBinding.instance.addObserver(this);
    if (kIsWeb) {
      _checkForUpdate();
      _updateCheckTimer = Timer.periodic(
        const Duration(minutes: 2),
        (_) => _checkForUpdate(),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkForUpdate();
  }

  Future<void> _checkForUpdate() async {
    if (!kIsWeb || _checkingForUpdate) return;
    _checkingForUpdate = true;
    try {
      final available = await _appUpdates.hasUpdate();
      if (mounted && available != _updateAvailable) {
        setState(() => _updateAvailable = available);
      }
    } on TimeoutException catch (error) {
      debugPrint('A verificação de atualização expirou: $error');
    } on http.ClientException catch (error) {
      debugPrint('Não foi possível verificar atualização: $error');
    } on AppUpdateCheckException catch (error) {
      debugPrint('Falha ao verificar versão do VetPro: $error');
    } finally {
      _checkingForUpdate = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _updateCheckTimer?.cancel();
    _appUpdates.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final page = _pages[_selectedIndex];
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'VetPro',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          if (_updateAvailable)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton.icon(
                onPressed: reloadForUpdate,
                icon: const Icon(Icons.system_update_alt),
                label: const Text('Atualizar'),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: switch (_selectedIndex) {
          0 => HomeDashboardScreen(
              database: widget.database,
              onOpenAnimals: () => setState(() => _selectedIndex = 1),
              onOpenReproduction: () => setState(() => _selectedIndex = 2),
              onOpenAgenda: () => setState(() => _selectedIndex = 3),
              onOpenMore: () => setState(() => _selectedIndex = 4),
            ),
          1 => AnimalRecordsScreen(
              database: widget.database,
              onManageFarms: () => setState(() => _selectedIndex = 4),
            ),
          2 => ReproductionScreen(database: widget.database),
          3 => AgendaScreen(database: widget.database),
          4 => FarmManagementScreen(database: widget.database),
          _ => _PlaceholderPage(page: page),
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          backgroundColor: Colors.transparent,
          builder: (_) => LocalAssistantSheet(database: widget.database),
        ),
        icon: const Icon(Icons.smart_toy_rounded),
        label: const Text('Assistente local'),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) {
          setState(() => _selectedIndex = index);
        },
        destinations: [
          for (final item in _pages)
            NavigationDestination(icon: Icon(item.icon), label: item.title),
        ],
      ),
    );
  }
}

class _HomePageData {
  const _HomePageData({
    required this.title,
    required this.icon,
    required this.message,
    required this.detail,
  });

  final String title;
  final IconData icon;
  final String message;
  final String detail;
}

class _PlaceholderPage extends StatelessWidget {
  const _PlaceholderPage({required this.page});

  final _HomePageData page;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 112),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  page.title,
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 20),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          page.icon,
                          size: 36,
                          color: const Color(0xFF14532D),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          page.message,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          page.detail,
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

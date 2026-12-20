import 'package:sqflite/sqflite.dart';

import '../core/reproduction/protocol_schedule.dart';
import 'agenda_repository.dart';
import 'health_stock_repository.dart';
import 'reproduction_repository.dart';
import 'veterinary_repository.dart';

class LocalAssistantRepository {
  LocalAssistantRepository(Database database)
      : _database = database,
        _records = VeterinaryRepository(database),
        _reproduction = ReproductionRepository(database),
        _agenda = AgendaRepository(database),
        _healthStock = HealthStockRepository(database);

  final Database _database;
  final VeterinaryRepository _records;
  final ReproductionRepository _reproduction;
  final AgendaRepository _agenda;
  final HealthStockRepository _healthStock;
  _PendingProtocolStart? _pendingProtocolStart;

  Future<String> greeting() async {
    final profile = await _records.getVeterinarian();
    final salutation = _timeGreeting();
    if (profile == null) {
      return '$salutation! Sou a assistente local do VetPro. '
          'Consulte animais, reprodução, agenda, saúde e estoque usando '
          'somente os dados salvos neste aparelho. Em que posso ajudar?';
    }
    return '$salutation, ${profile.salutation} ${profile.fullName}! '
        'Sou a assistente local do VetPro. Posso consultar animais, '
        'reprodução, agenda, saúde e estoque usando somente os dados '
        'salvos neste aparelho. Em que posso ajudar?';
  }

  Future<String> answer(String question) async {
    final normalized = _normalize(question);
    if (normalized.isEmpty) {
      return 'Escreva uma pergunta sobre seus registros locais.';
    }

    final profile = await _records.getVeterinarian();
    if (_isGreeting(normalized)) {
      final name = profile == null
          ? ''
          : ', ${profile.salutation} ${profile.fullName}';
      return '${_timeGreeting()}$name! Em que posso ajudar? Posso consultar '
          'animais, reprodução, agenda, saúde e estoque.';
    }
    if (profile == null) {
      return 'Ainda não há perfil cadastrado neste aparelho. '
          'Abra Mais e cadastre seu perfil para começar.';
    }

    final pending = _pendingProtocolStart;
    if (pending != null) {
      if (_isAffirmative(normalized)) {
        return _confirmProtocolStart(pending);
      }
      if (_isNegative(normalized)) {
        _pendingProtocolStart = null;
        return 'Protocolo não iniciado. A ação foi cancelada.';
      }
      _pendingProtocolStart = null;
    }

    if (_containsAny(normalized, ['iniciar protocolo', 'comecar protocolo'])) {
      return _prepareProtocolStart(normalized);
    }
    if (_containsAny(normalized, [
      'ajuda',
      'o que voce faz',
      'como funciona',
      'como cadastrar',
      'como usar',
      'onde fica',
    ])) {
      return _answerHelp(normalized);
    }
    if (_containsAny(normalized, [
      'dose',
      'sintoma',
      'doenca',
      'recomende',
      'devo usar',
      'o que usar',
    ])) {
      return 'Não faço diagnóstico nem recomendo remédios ou doses. Consulte '
          'o veterinário responsável. Posso consultar tratamentos já '
          'registrados, mas isso não é uma recomendação clínica. Não uso '
          'internet para buscar recomendações.';
    }
    if (_containsAny(normalized, ['estoque'])) {
      return _answerStock(normalized);
    }
    if (_containsAny(normalized, [
      'tratamento',
      'carencia',
      'leite',
      'carne',
      'medicamento',
      'remedio',
    ])) {
      return _answerTreatments(normalized);
    }
    if (_containsAny(normalized, [
      'saude',
      'notificac',
      'relatorio',
      'exportar',
      'pdf',
      'csv',
    ])) {
      return _answerHelp(normalized);
    }
    if (_containsAny(normalized, ['historico', 'linha do tempo', 'alteracoes'])) {
      return _answerAnimalHistory(normalized);
    }
    if (normalized.contains('diagnostico') &&
        _requestedEarTags(normalized).isNotEmpty) {
      return _answerAnimalHistory(normalized);
    }
    if (_containsAny(normalized, ['diagnostico', 'parto previsto'])) {
      return _answerReproductiveEvents(normalized);
    }
    if (normalized.contains('d8') || normalized.contains('dia 8')) {
      return _answerProtocolStage(normalized, 'D8');
    }
    final stage = RegExp(r'\bd(?:0|10)\b').firstMatch(normalized)?.group(0);
    if (stage != null) {
      return _answerProtocolStage(normalized, stage.toUpperCase());
    }
    if (normalized.contains('taxa') && normalized.contains('prenhez')) {
      return _answerPregnancyRate(normalized);
    }
    if (_containsAny(normalized, ['configuracao', 'intervalo', 'dias de protocolo'])) {
      return _answerProtocolSettings();
    }
    if (_containsAny(normalized, ['prenhe', 'prenhez', 'gravida'])) {
      return _answerPregnancies();
    }
    if (_containsAny(normalized, ['pendencia', 'atrasado', 'urgente'])) {
      return _answerPending(normalized);
    }
    if (_containsAny(normalized, ['agenda', 'compromisso', 'atendimento'])) {
      return _answerAgenda(normalized);
    }
    if (_containsAny(normalized, ['protocolo', 'protocolos', 'inseminacao'])) {
      return _answerProtocols(normalized);
    }
    final requestedStatus = _requestedAnimalStatus(normalized);
    if (requestedStatus != null) {
      return _answerAnimalsByStatus(requestedStatus, normalized);
    }
    if (_containsAny(normalized, ['fazenda', 'fazendas', 'cliente'])) {
      return _answerFarms(normalized);
    }
    if (_containsAny(normalized, ['perfil', 'telefone', 'veterinario'])) {
      return _answerProfile();
    }
    if (_containsAny(normalized, ['quantos', 'quantas', 'total'])) {
      return _answerCounts();
    }
    if (_containsAny(
          normalized,
          ['vaca', 'animal', 'brinco', 'ficha', 'situacao', 'raca', 'lote'],
        ) ||
        _requestedEarTags(normalized).isNotEmpty) {
      return _answerAnimal(question, normalized);
    }

    return 'Posso consultar dados que já estão salvos neste aparelho: '
        'ficha e situação dos animais, fazendas, D8, pendências, agenda, '
        'protocolos, taxa de prenhez, estoque e tratamentos/carências. Também '
        'posso iniciar um protocolo após sua confirmação. Notificações e '
        'relatórios ainda não estão disponíveis. Não uso internet nem invento '
        'informações.';
  }

  Future<String> _prepareProtocolStart(String normalized) async {
    final stopWords = <String>{
      'a',
      'animal',
      'brinco',
      'comecar',
      'da',
      'de',
      'do',
      'iniciar',
      'para',
      'protocolo',
      'vaca',
    };
    final tags = normalized
        .split(RegExp(r'[^a-z0-9-]+'))
        .where((term) => term.isNotEmpty && !stopWords.contains(term))
        .toSet();
    if (tags.isEmpty) {
      return 'Informe o brinco do animal. Exemplo: “iniciar protocolo 0460”.';
    }

    final animals = await _records.getAnimals();
    final matches = animals
        .where(
          (animal) => tags.any(
            (tag) => animal.earTag.toLowerCase() == tag.toLowerCase(),
          ),
        )
        .toList();
    if (matches.isEmpty) {
      return 'Não encontrei um animal ativo com esse brinco. '
          'Confira o número e tente novamente.';
    }
    var selectedMatches = matches;
    if (matches.length > 1) {
      selectedMatches = matches
          .where((animal) => normalized.contains(_normalize(animal.farmName)))
          .toList();
      if (selectedMatches.length != 1) {
        return 'Esse brinco existe em mais de uma fazenda. Inclua o nome da '
            'fazenda na mesma pergunta para evitar iniciar no animal errado.';
      }
    }

    final animal = selectedMatches.single;
    if (animal.status != AnimalStatus.empty) {
      return 'Não posso iniciar: ${animal.earTag} está com situação '
          '${animal.status.label}. O protocolo só pode começar em animal Vazia.';
    }
    final activeProtocols = await _reproduction.getProtocols();
    if (activeProtocols.any((protocol) => protocol.animalId == animal.id)) {
      return 'Não posso iniciar: ${animal.earTag} já tem um protocolo aberto.';
    }

    final settings = await _reproduction.getSettings();
    final dates = calculateProtocolDates(
      DateTime.now(),
      d8OffsetDays: settings.d8OffsetDays,
      d10OffsetDays: settings.d10OffsetDays,
    );
    _pendingProtocolStart = _PendingProtocolStart(
      animal: animal,
      dates: dates,
    );
    return 'Posso iniciar o protocolo para ${animal.earTag} · '
        '${animal.farmName} com estas datas: D0 ${_formatDate(dates.d0)}, '
        'D8 ${_formatDate(dates.d8)} e D10 ${_formatDate(dates.d10)}. '
        'Nada foi alterado ainda. Responda “sim” para confirmar ou “não” '
        'para cancelar.';
  }

  Future<String> _confirmProtocolStart(
    _PendingProtocolStart pending,
  ) async {
    _pendingProtocolStart = null;
    try {
      await _reproduction.startProtocol(
        animalId: pending.animal.id,
        startDate: pending.dates.d0,
      );
      return 'Protocolo iniciado para ${pending.animal.earTag} em '
          '${pending.animal.farmName}. D0 ${_formatDate(pending.dates.d0)}, '
          'D8 ${_formatDate(pending.dates.d8)} e '
          'D10 ${_formatDate(pending.dates.d10)}.';
    } catch (error) {
      return 'Não foi possível iniciar o protocolo. Nenhuma confirmação '
          'de sucesso foi registrada. Erro: $error';
    }
  }

  Future<String> _answerHelp(String question) async {
    if (_containsAny(question, ['internet', 'offline', 'privacidade', 'dados'])) {
      return 'O VetPro salva os registros neste aparelho/navegador e funciona '
          'offline após carregar. O assistente consulta esse banco local e não '
          'envia dados pela internet. Limpar os dados do navegador pode apagá-los.';
    }
    if (_containsAny(question, ['fazenda', 'cliente'])) {
      return 'Para cadastrar uma fazenda, abra Mais, toque em “Cadastrar '
          'fazenda” e informe o nome da fazenda e do cliente.';
    }
    if (_containsAny(question, ['animal', 'brinco', 'vaca'])) {
      return 'Abra Animais para cadastrar, buscar, editar ou arquivar um '
          'animal. É necessário cadastrar uma fazenda primeiro; o brinco deve '
          'ser único dentro dela.';
    }
    if (_containsAny(question, ['protocolo', 'reproducao', 'd0', 'd8', 'd10'])) {
      return 'Em Reprodução, selecione “Iniciar protocolo”, escolha um animal '
          'Vazia e confira as datas antes de confirmar. D8 só pode ser '
          'registrado após D0; a inseminação é registrada em D10.';
    }
    if (_containsAny(question, ['agenda', 'atendimento'])) {
      return 'Abra Agenda e toque no botão + para cadastrar um atendimento '
          'com fazenda, data, horário e observações. Etapas reprodutivas e '
          'eventos previstos aparecem automaticamente.';
    }
    if (_containsAny(question, ['estoque', 'tratamento', 'carencia'])) {
      return 'Saúde e estoque estão em Mais > Saúde e estoque. Cadastre itens '
          'por fazenda, registre entradas e saídas e informe produto, dose, via '
          'e carências ao registrar um tratamento. A baixa vinculada ao estoque '
          'é feita junto com o registro do tratamento.';
    }
    if (question.contains('saude')) {
      return 'Em Mais > Saúde e estoque, cadastre produtos por fazenda e '
          'registre tratamentos com dose, via e períodos de carência. Selecione '
          'um item do estoque para dar baixa automaticamente no tratamento.';
    }
    if (_containsAny(
      question,
      ['relatorio', 'exportar', 'notificac', 'pdf', 'csv'],
    )) {
      return 'Notificações locais e relatórios PDF/CSV ainda não estão '
          'disponíveis. Não vou afirmar que um arquivo foi gerado ou enviado.';
    }
    return 'Sou um assistente local de consultas e ações confirmadas. Posso '
        'ajudar com animais, fazendas, reprodução, agenda, saúde e estoque '
        'usando apenas os dados salvos neste aparelho; não dou diagnóstico '
        'clínico.';
  }

  Future<String> _answerStock(String question) async {
    var items = await _healthStock.getStock();
    if (items.isEmpty) {
      return 'Não há produtos cadastrados no estoque local.';
    }
    final asksLow = _containsAny(question, ['baixo', 'minimo', 'abaixo']);
    if (asksLow) {
      items = items.where((item) => item.isLow).toList();
      if (items.isEmpty) {
        return 'Nenhum produto está abaixo do mínimo cadastrado.';
      }
    }
    final matches = items.where((item) {
      final product = _normalize(item.productName);
      final farm = _normalize(item.farmName);
      return question.contains(product) || question.contains(farm);
    }).toList();
    if (matches.isNotEmpty) items = matches;

    final title = asksLow ? 'Estoque abaixo do mínimo' : 'Estoque cadastrado';
    final lines = items
        .take(20)
        .map(
          (item) =>
              '${item.productName} · ${item.farmName} · '
              '${_formatQuantity(item.quantityOnHand)} ${item.unit} '
              '(mínimo ${_formatQuantity(item.minimumQuantity)} ${item.unit})'
              '${item.isLow ? ' · BAIXO' : ''}',
        )
        .join('\n');
    return '$title (${items.length}):\n$lines'
        '${items.length > 20 ? '\nMostrando os primeiros 20.' : ''}';
  }

  Future<String> _answerTreatments(String question) async {
    var treatments = await _healthStock.getTreatments();
    if (treatments.isEmpty) {
      return 'Não há tratamentos registrados nos dados locais.';
    }
    final tags = _requestedEarTags(question);
    if (tags.isNotEmpty) {
      treatments = treatments
          .where((treatment) => tags.contains(treatment.earTag.toLowerCase()))
          .toList();
    }
    final milkOnly = question.contains('leite');
    final meatOnly = question.contains('carne');
    final asksWithdrawal = _containsAny(question, ['carencia', 'leite', 'carne']);
    if (asksWithdrawal) {
      final today = calendarDate(DateTime.now());
      treatments = treatments.where((treatment) {
        final milkWithheld = treatment.milkWithdrawalDays > 0 &&
            calendarDate(treatment.milkReleaseOn).isAfter(today);
        final meatWithheld = treatment.meatWithdrawalDays > 0 &&
            calendarDate(treatment.meatReleaseOn).isAfter(today);
        return (milkOnly && milkWithheld) ||
            (meatOnly && meatWithheld) ||
            (!milkOnly && !meatOnly && (milkWithheld || meatWithheld));
      }).toList();
      if (treatments.isEmpty) {
        return 'Não há carência ativa correspondente nos registros locais.';
      }
    }
    if (treatments.isEmpty) {
      return 'Não encontrei tratamentos para o brinco informado.';
    }
    final title = asksWithdrawal ? 'Carências ativas' : 'Tratamentos registrados';
    final lines = treatments
        .take(10)
        .map(
          (treatment) =>
              '${treatment.earTag} · ${treatment.farmName} · '
              '${treatment.product} · ${treatment.dose} · ${treatment.route} · '
              'aplicado ${_formatDate(treatment.treatedOn)} · '
              'leite libera ${_formatDate(treatment.milkReleaseOn)} · '
              'carne libera ${_formatDate(treatment.meatReleaseOn)}',
        )
        .join('\n');
    return '$title (${treatments.length}):\n$lines'
        '${treatments.length > 10 ? '\nMostrando os primeiros 10.' : ''}';
  }

  Future<String> _answerProtocolSettings() async {
    final settings = await _reproduction.getSettings();
    return 'Configuração atual: D8 no dia ${settings.d8OffsetDays}, '
        'D10 no dia ${settings.d10OffsetDays}, diagnóstico ${settings.diagnosisAfterInseminationDays} '
        'dias após a inseminação e gestação de ${settings.gestationDays} dias.';
  }

  Future<String> _answerProfile() async {
    final profile = await _records.getVeterinarian();
    if (profile == null) {
      return 'Não há perfil cadastrado neste aparelho. Abra Mais para '
          'adicionar nome, tratamento e telefone.';
    }
    return 'Perfil local: ${profile.salutation} ${profile.fullName} · '
        'telefone ${profile.phone}.';
  }

  Future<String> _answerProtocolStage(String question, String code) async {
    final today = calendarDate(DateTime.now());
    final asksTomorrow = question.contains('amanha');
    final asksToday = question.contains('hoje');
    final targetDate = asksTomorrow
        ? today.add(const Duration(days: 1))
        : today;
    final overdueOnly = question.contains('atrasado');
    final tasks = await _reproduction.getPendingTasks(
      throughDate: overdueOnly
          ? today
          : asksToday || asksTomorrow
              ? targetDate
              : null,
    );
    final tags = _requestedEarTags(question);
    var dueTasks = tasks
        .where(
          (task) =>
              task.title == 'Etapa $code' &&
              (tags.isEmpty ||
                  (task.earTag != null &&
                      tags.contains(task.earTag!.toLowerCase()))) &&
              (overdueOnly
                  ? calendarDate(task.dueDate).isBefore(today)
                  : asksToday || asksTomorrow
                      ? _sameDay(task.dueDate, targetDate)
                      : true),
        )
        .toList();
    if (!overdueOnly && !asksToday && !asksTomorrow && dueTasks.isNotEmpty) {
      final upcoming = dueTasks
          .where((task) => !calendarDate(task.dueDate).isBefore(today))
          .toList()
        ..sort((first, second) => first.dueDate.compareTo(second.dueDate));
      if (upcoming.isNotEmpty) {
        final nextDate = calendarDate(upcoming.first.dueDate);
        dueTasks = upcoming
            .where((task) => _sameDay(task.dueDate, nextDate))
            .toList();
      } else {
        dueTasks = dueTasks
            .where((task) => calendarDate(task.dueDate).isBefore(today))
            .toList()
          ..sort((first, second) => second.dueDate.compareTo(first.dueDate));
        if (dueTasks.isNotEmpty) {
          final latestOverdueDate = calendarDate(dueTasks.first.dueDate);
          dueTasks = dueTasks
              .where((task) => _sameDay(task.dueDate, latestOverdueDate))
              .toList();
        }
      }
    }
    if (dueTasks.isEmpty) {
      return overdueOnly
          ? 'Não encontrei $code atrasado nos registros locais.'
          : asksToday || asksTomorrow
              ? 'Não encontrei $code previsto para ${_formatDate(targetDate)} '
                  'nos registros locais.'
              : 'Não encontrei etapas $code pendentes nos registros locais.';
    }
    return overdueOnly
        ? '$code atrasado (${dueTasks.length}):\n'
            '${dueTasks.map(_formatTask).join('\n')}'
        : '$code previsto para ${_formatDate(dueTasks.first.dueDate)} '
            '(${dueTasks.length}):\n'
        '${dueTasks.map(_formatTask).join('\n')}';
  }

  Future<String> _answerReproductiveEvents(String question) async {
    final title = question.contains('parto')
        ? 'Parto previsto'
        : 'Diagnóstico de prenhez';
    final tasks = await _reproduction.getPendingTasks();
    final tags = _requestedEarTags(question);
    final relevant = tasks
        .where(
          (task) =>
              task.title == title &&
              (tags.isEmpty ||
                  (task.earTag != null &&
                      tags.contains(task.earTag!.toLowerCase()))),
        )
        .toList()
      ..sort((first, second) => first.dueDate.compareTo(second.dueDate));
    if (relevant.isEmpty) {
      return 'Não encontrei $title pendente'
          '${tags.isEmpty ? '' : ' para o brinco informado'} nos registros locais.';
    }
    return '$title (${relevant.length}):\n'
        '${relevant.take(20).map(_formatTask).join('\n')}'
        '${relevant.length > 20 ? '\nMostrando os primeiros 20.' : ''}';
  }

  Future<String> _answerPregnancies() async {
    final animals = await _records.getAnimals();
    final pregnant = animals
        .where((animal) => animal.status == AnimalStatus.pregnant)
        .toList();
    if (pregnant.isEmpty) {
      return 'Não há animais marcados como prenhes no cadastro local.';
    }
    return 'Há ${pregnant.length} animal(is) marcado(s) como prenhe(s):\n'
        '${pregnant.take(10).map(_formatAnimal).join('\n')}'
        '${pregnant.length > 10 ? '\nMostrando os primeiros 10.' : ''}';
  }

  Future<String> _answerPregnancyRate(String question) async {
    final profile = await _records.getVeterinarian();
    if (profile == null) {
      return 'Cadastre o perfil do veterinário antes de consultar indicadores.';
    }

    final dimension = question.contains('touro')
        ? 'i.bull_or_semen'
        : question.contains('lote')
            ? 'a.lot'
            : question.contains('mes')
                ? "substr(d.examined_on, 1, 7)"
                : null;
    final rows = await _database.rawQuery(
      '''
      SELECT ${dimension ?? "'Geral'"} AS group_name,
             COUNT(*) AS diagnosis_count,
             SUM(CASE WHEN d.result = ? THEN 1 ELSE 0 END) AS pregnant_count
      FROM pregnancy_diagnoses d
      JOIN inseminations i ON i.id = d.insemination_id
      JOIN animals a ON a.id = i.animal_id
      JOIN farms f ON f.id = a.farm_id
      WHERE d.examined_on IS NOT NULL AND f.veterinarian_id = ?
      ${dimension == null ? '' : 'GROUP BY $dimension'}
      ORDER BY group_name
      ''',
      [PregnancyResult.pregnant.databaseValue, profile.id],
    );
    final results = rows.where((row) => row['diagnosis_count'] != 0).toList();
    if (results.isEmpty) {
      return 'Ainda não há diagnósticos registrados para calcular a taxa '
          'de prenhez.';
    }

    final lines = results.map((row) {
      final total = row['diagnosis_count']! as int;
      final pregnant = row['pregnant_count']! as int;
      final rate = pregnant * 100 / total;
      final label = dimension == null ? 'Geral' : row['group_name'];
      return '$label: ${rate.toStringAsFixed(1)}% '
          '($pregnant prenhe(s) em $total diagnóstico(s))';
    });
    return 'Taxa calculada somente com diagnósticos registrados:\n'
        '${lines.join('\n')}';
  }

  Future<String> _answerAnimalsByStatus(
    AnimalStatus status,
    String question,
  ) async {
    final animals = (await _records.getAnimals())
        .where((animal) => animal.status == status)
        .toList();
    if (_containsAny(question, ['quantos', 'quantas', 'total'])) {
      return 'Há ${animals.length} animal(is) com situação ${status.label}.';
    }
    if (animals.isEmpty) {
      return 'Não há animais com situação ${status.label} nos registros locais.';
    }
    return 'Animais com situação ${status.label} (${animals.length}):\n'
        '${animals.take(20).map(_formatAnimal).join('\n')}'
        '${animals.length > 20 ? '\nMostrando os primeiros 20.' : ''}';
  }

  Future<String> _answerFarms(String question) async {
    final farms = await _records.getFarms();
    if (farms.isEmpty) {
      return 'Não há fazendas cadastradas neste aparelho.';
    }
    if (_containsAny(question, ['quantas', 'quantos', 'total'])) {
      return 'Há ${farms.length} fazenda(s) cadastrada(s): '
          '${farms.map((farm) => farm.name).join(', ')}.';
    }
    return 'Fazendas cadastradas (${farms.length}):\n'
        '${farms.map((farm) => '${farm.name} · ${farm.clientName}').join('\n')}';
  }

  Future<String> _answerPending(String question) async {
    final today = calendarDate(DateTime.now());
    final asksTomorrow = question.contains('amanha');
    final targetDate =
        asksTomorrow ? today.add(const Duration(days: 1)) : today;
    final tasks = await _reproduction.getPendingTasks(throughDate: targetDate);
    final appointments = await _agenda.getAppointments();
    final overdueOnly =
        question.contains('atrasado') && !question.contains('hoje');
    final dueTasks = tasks
        .where(
          (task) => overdueOnly
              ? calendarDate(task.dueDate).isBefore(today)
              : asksTomorrow
                  ? _sameDay(task.dueDate, targetDate)
                  : !calendarDate(task.dueDate).isAfter(today),
        )
        .toList();
    final dueAppointments = appointments
        .where(
          (appointment) =>
              overdueOnly
                  ? calendarDate(appointment.scheduledAt).isBefore(today)
                  : asksTomorrow
                      ? _sameDay(appointment.scheduledAt, targetDate)
                      : !calendarDate(appointment.scheduledAt).isAfter(today),
        )
        .toList();
    if (dueTasks.isEmpty && dueAppointments.isEmpty) {
      return overdueOnly
          ? 'Não há pendências atrasadas nos registros locais.'
          : asksTomorrow
              ? 'Não há pendências previstas para amanhã nos registros locais.'
          : 'Não há pendências vencidas ou previstas para hoje nos registros locais.';
    }
    final entries = <String>[
      for (final task in dueTasks) _formatTask(task),
      for (final appointment in dueAppointments)
        '${appointment.kind} · ${appointment.farmName} · '
            '${_formatDate(appointment.scheduledAt)}',
    ];
    final label = overdueOnly
        ? 'Pendências atrasadas'
        : asksTomorrow
            ? 'Pendências para amanhã'
            : 'Pendências vencidas ou para hoje';
    return '$label '
        '(${entries.length}):\n'
        '${entries.take(10).join('\n')}'
        '${entries.length > 10 ? '\nMostrando as primeiras 10.' : ''}';
  }

  Future<String> _answerAgenda(String question) async {
    final today = calendarDate(DateTime.now());
    final weekView = _containsAny(question, ['semana', 'proximos', 'proximas']);
    final targetDate = question.contains('amanha')
        ? today.add(const Duration(days: 1))
        : today;
    final throughDate = weekView
        ? today.add(const Duration(days: 7))
        : targetDate;
    final tasks = await _reproduction.getPendingTasks(throughDate: throughDate);
    final appointments = await _agenda.getAppointments();
    final entries = <String>[
      for (final task in tasks)
        if (weekView
            ? !calendarDate(task.dueDate).isBefore(today)
            : _sameDay(task.dueDate, targetDate))
          _formatTask(task),
      for (final appointment in appointments)
        if (weekView
            ? !calendarDate(appointment.scheduledAt).isBefore(today) &&
                !calendarDate(appointment.scheduledAt).isAfter(throughDate)
            : _sameDay(appointment.scheduledAt, targetDate))
          '${appointment.kind} · ${appointment.farmName} · '
              '${_formatTime(appointment.scheduledAt)}',
    ];
    if (entries.isEmpty) {
      return weekView
          ? 'Não encontrei compromissos ou etapas nos próximos 7 dias.'
          : 'Não encontrei compromissos ou etapas para '
              '${_formatDate(targetDate)} nos registros locais.';
    }
    return weekView
        ? 'Agenda dos próximos 7 dias:\n${entries.join('\n')}'
        : 'Agenda de ${_formatDate(targetDate)}:\n${entries.join('\n')}';
  }

  Future<String> _answerProtocols(String question) async {
    final tags = _requestedEarTags(question);
    final protocols = (await _reproduction.getProtocols())
        .where(
          (protocol) =>
              tags.isEmpty || tags.contains(protocol.earTag.toLowerCase()),
        )
        .toList();
    if (_containsAny(question, ['quantos', 'quantas', 'total'])) {
      return 'Há ${protocols.length} protocolo(s) reprodutivo(s) aberto(s).';
    }
    if (protocols.isEmpty) {
      return 'Não há protocolos reprodutivos abertos nos registros locais.';
    }
    final entries = protocols
        .map(
          (protocol) =>
              '${protocol.earTag} · ${protocol.farmName} · '
              'iniciado em ${_formatDate(protocol.startDate)}',
        )
        .take(10)
        .join('\n');
    return 'Protocolos abertos (${protocols.length}):\n$entries'
        '${protocols.length > 10 ? '\nMostrando os primeiros 10.' : ''}';
  }

  Future<String> _answerCounts() async {
    final farms = await _records.getFarms();
    final animals = await _records.getAnimals();
    final pregnant = animals
        .where((animal) => animal.status == AnimalStatus.pregnant)
        .length;
    return 'Nos registros locais há ${farms.length} fazenda(s), '
        '${animals.length} animal(is) ativo(s) e $pregnant prenhe(s).';
  }

  Future<String> _answerAnimal(String original, String normalized) async {
    final ignored = <String>{
      'a',
      'as',
      'de',
      'da',
      'das',
      'do',
      'dos',
      'e',
      'em',
      'ficha',
      'me',
      'mostre',
      'o',
      'por',
      'qual',
      'situacao',
      'sobre',
      'vaca',
      'vacas',
      'animal',
      'brinco',
    };
    final terms = normalized
        .split(RegExp(r'[^a-z0-9-]+'))
        .where((term) => term.length >= 2 && !ignored.contains(term))
        .take(5);
    final matches = <String, AnimalRecord>{};
    for (final term in terms) {
      for (final animal in await _records.getAnimals(search: term)) {
        matches[animal.id] = animal;
      }
    }
    if (matches.isEmpty) {
      return 'Não encontrei “${original.trim()}” nos animais ativos deste aparelho.';
    }
    if (matches.length > 1) {
      return 'Encontrei ${matches.length} animais. Informe o brinco completo '
          'para eu identificar o cadastro certo.';
    }
    return _formatAnimal(matches.values.single);
  }

  Future<String> _answerAnimalHistory(String question) async {
    final tags = _requestedEarTags(question);
    if (tags.isEmpty) {
      return 'Informe o brinco para consultar o histórico reprodutivo. '
          'O registro de quem editou cada campo ainda não está disponível.';
    }

    final profile = await _records.getVeterinarian();
    if (profile == null) {
      return 'Cadastre o perfil do veterinário antes de consultar o histórico.';
    }
    final requestedTags = tags.toList();
    final placeholders = List.filled(requestedTags.length, '?').join(', ');
    var animals = await _database.rawQuery(
      '''
      SELECT a.id, a.ear_tag, a.breed, a.lot, a.status, f.name AS farm_name
      FROM animals a
      JOIN farms f ON f.id = a.farm_id
      WHERE f.veterinarian_id = ? AND a.ear_tag COLLATE NOCASE IN ($placeholders)
      ORDER BY a.created_at
      ''',
      [profile.id, ...requestedTags],
    );
    if (animals.isEmpty) {
      return 'Não encontrei esse brinco nos registros deste aparelho.';
    }
    if (animals.length > 1) {
      final farmMatches = animals
          .where((animal) => question.contains(_normalize(animal['farm_name']! as String)))
          .toList();
      if (farmMatches.length != 1) {
        return 'Esse brinco existe em mais de uma fazenda. Informe também '
            'o nome da fazenda para consultar o histórico correto.';
      }
      animals = farmMatches;
    }

    final animal = animals.single;
    final animalId = animal['id']! as String;
    final steps = await _database.rawQuery(
      '''
      SELECT s.code, s.due_date, s.completed_at, p.start_date
      FROM protocol_steps s
      JOIN protocols p ON p.id = s.protocol_id
      WHERE p.animal_id = ?
      ORDER BY p.start_date, s.due_date
      ''',
      [animalId],
    );
    final cycles = await _database.rawQuery(
      '''
      SELECT i.occurred_on, i.bull_or_semen, i.semen_batch, i.inseminator,
             d.due_date AS diagnosis_due, d.examined_on, d.result,
             COALESCE(
               b.expected_on,
               date(i.occurred_on, '+' || c.gestation_days || ' days')
             ) AS expected_on,
             b.occurred_on AS calved_on
      FROM inseminations i
      JOIN protocols p ON p.id = i.protocol_id
      JOIN protocol_configs c ON c.id = p.config_id
      LEFT JOIN pregnancy_diagnoses d ON d.insemination_id = i.id
      LEFT JOIN calvings b ON b.protocol_id = i.protocol_id
      WHERE i.animal_id = ?
      ORDER BY i.occurred_on
      ''',
      [animalId],
    );
    final treatments = await _healthStock.getTreatments(animalId: animalId);
    final entries = <String>[
      for (final step in steps)
        if (step['code'] == 'D0')
          'Protocolo iniciado em ${_formatDate(DateTime.parse(step['start_date']! as String))}.',
      for (final step in steps)
        '${step['code']} previsto para '
            '${_formatDate(DateTime.parse(step['due_date']! as String))}'
            '${step['completed_at'] == null ? ' · pendente' : ' · concluído em ${_formatDate(DateTime.parse(step['completed_at']! as String))}'}.',
      for (final cycle in cycles) ...[
        'Inseminação em ${_formatDate(DateTime.parse(cycle['occurred_on']! as String))} · '
            '${cycle['bull_or_semen']} · partida ${cycle['semen_batch']} · '
            'inseminador ${cycle['inseminator']}.',
        if (cycle['diagnosis_due'] != null &&
            cycle['examined_on'] == null)
          'Diagnóstico de prenhez previsto para '
              '${_formatDate(DateTime.parse(cycle['diagnosis_due']! as String))}.',
        if (cycle['examined_on'] != null)
          'Diagnóstico em ${_formatDate(DateTime.parse(cycle['examined_on']! as String))}: '
              '${_diagnosisLabel(cycle['result'] as String?)}.',
        if (cycle['result'] == PregnancyResult.pregnant.databaseValue &&
            cycle['expected_on'] != null &&
            cycle['calved_on'] == null)
          'Parto previsto para '
              '${_formatDate(DateTime.parse(cycle['expected_on']! as String))}.',
        if (cycle['calved_on'] != null)
          'Parto em ${_formatDate(DateTime.parse(cycle['calved_on']! as String))} '
              '(previsto para ${_formatDate(DateTime.parse(cycle['expected_on']! as String))}).',
      ],
      for (final treatment in treatments)
        'Tratamento em ${_formatDate(treatment.treatedOn)}: '
            '${treatment.product} · ${treatment.dose} · ${treatment.route} · '
            'leite liberado a partir de ${_formatDate(treatment.milkReleaseOn)} · '
            'carne liberada a partir de ${_formatDate(treatment.meatReleaseOn)}.',
    ];
    final header = '${animal['ear_tag']} · ${animal['breed']} · '
        '${animal['farm_name']} · lote ${animal['lot']} · '
        '${AnimalStatus.fromDatabase(animal['status']! as String).label}';
    return 'Ficha: $header\n'
        '${entries.isEmpty ? 'Sem eventos reprodutivos registrados.' : entries.join('\n')}\n'
        'O histórico de edições (quem alterou outros campos e quando) ainda '
        'não está disponível.';
  }

  String _diagnosisLabel(String? result) => switch (result) {
        'pregnant' => 'Prenhe',
        'empty' => 'Vazia',
        'repeat_protocol' => 'Repetir protocolo',
        _ => 'Resultado não registrado',
      };

  String _formatAnimal(AnimalRecord animal) =>
      '${animal.earTag} · ${animal.breed} · ${animal.farmName} · '
      'lote ${animal.lot} · ${animal.status.label}'
      '${animal.birthDate == null ? '' : ' · nasc. ${_formatDate(animal.birthDate!)}'}';

  String _formatTask(ReproductionTask task) =>
      '${task.title}${task.earTag == null ? '' : ' · ${task.earTag}'} · '
      '${task.farmName} · ${_formatDate(task.dueDate)}';

  bool _sameDay(DateTime first, DateTime second) =>
      calendarDate(first) == calendarDate(second);

  bool _containsAny(String text, List<String> options) =>
      options.any(text.contains);

  bool _isGreeting(String question) {
    final clean = question
        .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return const {
      'oi',
      'ola',
      'bom dia',
      'boa tarde',
      'boa noite',
      'e ai',
      'tudo bem',
      'oi tudo bem',
      'ola tudo bem',
      'bom dia tudo bem',
      'boa tarde tudo bem',
      'boa noite tudo bem',
      'oi assistente',
      'ola assistente',
      'bom dia assistente',
      'boa tarde assistente',
      'boa noite assistente',
    }.contains(clean);
  }

  String _timeGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Bom dia';
    if (hour < 18) return 'Boa tarde';
    return 'Boa noite';
  }

  AnimalStatus? _requestedAnimalStatus(String question) {
    if (_containsAny(question, ['vazias', 'vazia', 'vazios', 'vazio'])) {
      return AnimalStatus.empty;
    }
    if (_containsAny(question, ['em protocolo', 'protocoladas'])) {
      return AnimalStatus.inProtocol;
    }
    if (_containsAny(question, ['inseminada', 'inseminadas'])) {
      return AnimalStatus.inseminated;
    }
    if (_containsAny(question, ['lactacao', 'lactantes', 'lactando'])) {
      return AnimalStatus.lactating;
    }
    if (_containsAny(question, ['crias', 'bezerro', 'bezerros'])) {
      return AnimalStatus.calf;
    }
    return null;
  }

  bool _isAffirmative(String question) {
    final clean = question
        .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return const {
      'sim',
      's',
      'confirmar',
      'confirmo',
      'confirmado',
      'confirmada',
      'pode',
      'pode iniciar',
    }.contains(clean);
  }

  bool _isNegative(String question) {
    final clean = question
        .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return const {
      'nao',
      'n',
      'cancelar',
      'cancela',
      'desistir',
      'nao quero',
    }.contains(clean);
  }

  Set<String> _requestedEarTags(String question) => RegExp(
        r'\b[a-z0-9-]*\d[a-z0-9-]*\b',
      )
          .allMatches(question)
          .map((match) => match.group(0)!)
          .where(
            (tag) =>
                !const {'d0', 'd8', 'd10'}.contains(tag) &&
                !(tag == '8' && question.contains('dia 8')),
          )
          .toSet();

  String _normalize(String value) {
    var normalized = value.trim().toLowerCase();
    const replacements = <String, String>{
      'á': 'a',
      'à': 'a',
      'ã': 'a',
      'â': 'a',
      'é': 'e',
      'ê': 'e',
      'í': 'i',
      'ó': 'o',
      'ô': 'o',
      'õ': 'o',
      'ú': 'u',
      'ü': 'u',
      'ç': 'c',
    };
    for (final entry in replacements.entries) {
      normalized = normalized.replaceAll(entry.key, entry.value);
    }
    return normalized;
  }
}

class _PendingProtocolStart {
  const _PendingProtocolStart({required this.animal, required this.dates});

  final AnimalRecord animal;
  final ProtocolDates dates;
}

String _formatDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/'
    '${date.month.toString().padLeft(2, '0')}/${date.year}';

String _formatTime(DateTime date) =>
    '${date.hour.toString().padLeft(2, '0')}:'
    '${date.minute.toString().padLeft(2, '0')}';

String _formatQuantity(double value) => value
    .toStringAsFixed(2)
    .replaceFirst(RegExp(r'0+$'), '')
    .replaceFirst(RegExp(r'\.$'), '');

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ambiente_app.dart';
import '../erros/falha_app.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Log de ações e erros do app (docs/SOUPM_2_2.md §9.2; regra "Tudo tem log").
//
// Toda interação vira um evento `<modulo>.<acao>` e todo erro, mostrado ou
// não, vira um registro com código. Tudo entra numa fila local (até 500, os
// mais antigos saem primeiro) e vai em lotes para `log.php`: de tempos em
// tempos, ao ir para o fundo e ao abrir. Sem rede, espera. Erro do próprio
// envio não gera log, para não entrar em laço.
//
// Quanto custava, e por que o ritmo mudou (docs/CARGA_DO_APP.md 2.3, medido
// em 16/12/2026): o log sozinho era 15.741 dos 133.586 pedidos do app em
// dezembro, 2,65 por abertura, o endpoint mais chamado de todos. O relógio
// disparava a cada 30 s e encontrava um punhado de eventos, então o app
// abria conexão para entregar quase nada. Agora o relógio é de 180 s, e os
// eventos de muito volume e pouco proveito deixaram de virar linha: só o
// `app.abrir` responde por 23,2% dos registros, o `tela.abrir` por 19,1% e o
// `sessao.biometria` por 18,5%. Deste último nada foi cortado: ele é a fonte
// do indicador "Com biometria" do painel (ver [RegistroLog.soSeFalharPadrao]).
//
// Lote, intervalo, liga/desliga e as duas listas vêm do painel
// (`soupm_config`, chave `log`), não do código: era a regra "nada de
// configuração fixa no app" do CLAUDE.md sendo quebrada justamente onde a
// chave já existia no banco e o app a ignorava.
//
// Nunca entra no log: senha, MD5, token, CPF completo, valores e conteúdo de
// documentos. Os dados extras passam por [_limpar] antes de entrar na fila.
//
// Log leve (decisão do usuário, 22/10/2026): os últimos 20 eventos da sessão
// ficam só na memória e vão junto com cada erro (`passos`), para o suporte ver
// o caminho até ele. Os eventos de [soPassos] nunca viram linha no banco.
// ─────────────────────────────────────────────────────────────────────────────

/// Onde a fila fica guardada entre uma abertura e outra.
abstract class ArmazemLog {
  Future<List<Map<String, Object?>>> ler();
  Future<void> gravar(List<Map<String, Object?>> itens);
}

class ArmazemLogPreferencias implements ArmazemLog {
  static const _chave = 'soupm_log_fila';

  @override
  Future<List<Map<String, Object?>>> ler() async {
    final prefs = await SharedPreferences.getInstance();
    final bruto = prefs.getString(_chave);
    if (bruto == null) return [];
    try {
      return (jsonDecode(bruto) as List)
          .map((e) => Map<String, Object?>.from(e as Map))
          .toList();
    } catch (_) {
      return [];
    }
  }

  @override
  Future<void> gravar(List<Map<String, Object?>> itens) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_chave, jsonEncode(itens));
  }
}

/// Manda um lote ao servidor. Lança se não foi aceito.
typedef EnviarLog = Future<void> Function(List<Map<String, Object?>> itens);

class RegistroLog {
  RegistroLog({
    required ArmazemLog armazem,
    required EnviarLog enviar,
    required String? Function() matricula,
    String? aparelhoId,
    this.limite = 500,
    ConfigLog config = const ConfigLog(),
  })  : _config = config,
        _armazem = armazem,
        _enviar = enviar,
        _matricula = matricula,
        _aparelhoId = aparelhoId ?? _idAleatorio(),
        sessaoId = _idAleatorio();

  /// Instância do app, criada no `main`. Nula nos testes que não a usam:
  /// [registrar] e [registrarErro] simplesmente não fazem nada.
  static RegistroLog? atual;

  final ArmazemLog _armazem;
  final EnviarLog _enviar;
  final String? Function() _matricula;
  final String _aparelhoId;

  /// Muda a cada abertura do app; junta tudo o que o militar fez numa sessão.
  final String sessaoId;
  final int limite;

  ConfigLog _config;

  /// O que o painel mandou (ou o padrão do app, enquanto ele não chega).
  ConfigLog get config => _config;

  int get lote => _config.lote;

  /// Troca a configuração em uso. Reinicia o relógio quando o intervalo
  /// mudou e ele estava correndo, senão a mudança só valeria na abertura
  /// seguinte.
  void aplicar(ConfigLog nova) {
    final mudouRitmo = nova.intervalo != _config.intervalo;
    _config = nova;
    if (mudouRitmo && _relogio != null) iniciarRelogio();
  }

  /// Movimentos que, por padrão, só servem de contexto para um erro.
  ///
  /// `tela.abrir` entrou em 16/12/2026: eram 19,1% dos registros e o painel
  /// já conta a mesma coisa pelo `funcao.tocar`, que diz o que o militar
  /// escolheu. Nos passos do erro ele continua, que é onde serve — mostrar o
  /// caminho até a falha.
  static const soPassosPadrao = {
    'app.fundo',
    'app.voltar',
    'tela.sair',
    'rede.trocou',
    'config.recebida',
    'tela.abrir',
    'comunicado.popup_fechar',
  };

  /// Eventos que só viram linha quando deram errado.
  ///
  /// **Vazio de propósito, e a lista do painel manda aqui.** `sessao.biometria`
  /// chegou a entrar nesta lista em 16/12/2026, porque eram 18,5% dos
  /// registros e quase todos diziam só "o Face ID funcionou". Era o corte
  /// errado: o painel conta **esse evento** no funil de adoção
  /// (`Indicadores.php`, "Com biometria": militares distintos com o evento em
  /// 30 dias). Guardando só a falha, o indicador passaria a contar quem tem
  /// problema com o Face ID em vez de quem o usa — e cairia sem dar erro
  /// nenhum, que é o §37 e o §52 outra vez, dentro da própria tela que existe
  /// para medir.
  ///
  /// Antes de pôr um evento aqui: procure quem o lê no painel. Volume alto
  /// não quer dizer sem dono.
  static const soSeFalharPadrao = <String>{};

  static const maxPassos = 20;
  final _passos = <Map<String, Object?>>[];

  /// Cópia dos últimos passos (para testes e para a tela de erro).
  List<Map<String, Object?>> get passos => List.unmodifiable(_passos);

  // Leitura e gravação da fila uma de cada vez (APRENDIZADOS §26).
  Future<void> _fila = Future.value();
  bool _enviando = false;
  Timer? _relogio;

  Future<void> evento(
    String nome, {
    String? chave,
    String resultado = 'ok',
    String? codigo,
    Map<String, Object?>? dados,
  }) {
    _passos.add({
      'evento': nome,
      if (chave != null) 'chave': chave,
      if (resultado != 'ok') 'resultado': resultado,
      if (codigo != null) 'codigo': codigo,
      'em': DateTime.now().toIso8601String(),
    });
    if (_passos.length > maxPassos) _passos.removeAt(0);
    if (!_config.ativo) return Future.value();
    if (_config.soPassos.contains(nome)) return Future.value();
    if (resultado == 'ok' && _config.soSeFalhar.contains(nome)) {
      return Future.value();
    }
    return _acrescentar({
      'tipo': 'evento',
      'evento': nome,
      'chave': chave,
      'resultado': resultado,
      'codigo': codigo,
      if (dados != null) 'dados': _limpar(dados),
    });
  }

  Future<void> erro(
    FalhaApp falha, {
    String? tela,
    bool mostrado = true,
    String? pilha,
  }) =>
      !_config.ativo
          ? Future.value()
          : _acrescentar({
        'tipo': 'erro',
        'codigo': falha.codigo,
        'modulo': falha.codigo.split('-').first,
        'origem': falha.origem.name,
        'tela': tela,
        'mensagem': falha.detalhe ?? falha.titulo,
        'pilha': pilha,
        'mostrado': mostrado,
        if (_passos.isNotEmpty) 'passos': List.of(_passos),
      });

  /// Manda o lote mais antigo. Só tira da fila o que o servidor aceitou.
  ///
  /// [minimo] evita abrir conexão para entregar quase nada: a abertura do app
  /// chama com 2, então uma fila que só tem o `app.abrir` espera o relógio ou
  /// a ida para o fundo, em vez de gastar um pedido com um registro só.
  Future<void> enviar({int minimo = 1}) async {
    if (_enviando) return;
    _enviando = true;
    try {
      final itens = await _emFila(_armazem.ler);
      if (itens.length < minimo) return;
      final pedaco = itens.take(lote).toList();
      await _enviar(pedaco);
      await _emFila(() async {
        final agora = await _armazem.ler();
        // Tira só os que foram enviados (pelo id), mesmo que entrem outros
        // enquanto o lote viajava.
        final ids = pedaco.map((e) => e['id']).toSet();
        await _armazem
            .gravar(agora.where((e) => !ids.contains(e['id'])).toList());
      });
    } catch (e) {
      // Sem rede ou servidor fora: fica para a próxima. Não vira log.
      debugPrint('[LOG] envio adiado: $e');
    } finally {
      _enviando = false;
    }
  }

  /// Envio de tempos em tempos enquanto o app está aberto, no intervalo que
  /// o painel definir ([ConfigLog.intervalo]).
  void iniciarRelogio({Duration? intervalo}) {
    _relogio?.cancel();
    _relogio = Timer.periodic(intervalo ?? _config.intervalo, (_) => enviar());
  }

  void pararRelogio() => _relogio?.cancel();

  Future<void> _acrescentar(Map<String, Object?> item) => _emFila(() async {
        final itens = await _armazem.ler();
        itens.add({
          'id': _idAleatorio(),
          ...item,
          'ocorrido_em': DateTime.now().toIso8601String(),
          'matricula': _matricula(),
          'aparelho_id': _aparelhoId,
          'sessao_id': sessaoId,
          'plataforma': AmbienteApp.plataforma,
          'app_versao': AmbienteApp.versao,
          'app_build': AmbienteApp.build,
          'aparelho': AmbienteApp.aparelho,
        });
        final sobra = itens.length - limite;
        await _armazem.gravar(sobra > 0 ? itens.sublist(sobra) : itens);
      });

  Future<T> _emFila<T>(Future<T> Function() passo) {
    final r = _fila.then((_) => passo());
    _fila = r.then((_) {}, onError: (_) {});
    return r;
  }

  static final _sensivel = RegExp(
      r'senha|password|md5|cpf|token|valor|conteudo',
      caseSensitive: false);

  static Map<String, Object?> _limpar(Map<String, Object?> dados) =>
      Map.fromEntries(dados.entries.where((e) => !_sensivel.hasMatch(e.key)));

  static String _idAleatorio() {
    final r = Random.secure();
    return List.generate(
        16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }
}

/// O que o painel manda sobre o log (`soupm_config`, chave `log`).
///
/// A chave existe em produção desde a fase 0 da 2.2 e o app ignorava os três
/// campos dela — contra a regra "nada de texto ou configuração fixa no app"
/// do CLAUDE.md. Agora ela manda, e mexer no ritmo do log deixa de exigir
/// versão nova (docs/CARGA_DO_APP.md 2.4).
///
/// Valor ausente ou fora da faixa usa o padrão do app: configuração errada no
/// painel não pode calar o log nem inundar o servidor.
class ConfigLog {
  const ConfigLog({
    this.ativo = true,
    this.lote = 50,
    this.intervalo = const Duration(seconds: 180),
    this.soPassos = RegistroLog.soPassosPadrao,
    this.soSeFalhar = RegistroLog.soSeFalharPadrao,
  });

  /// Desligado, nada é gravado nem enviado. Os passos continuam só na
  /// memória, porque a tela de erro os mostra ao militar.
  final bool ativo;

  /// Quantos registros por pedido.
  final int lote;

  /// De quanto em quanto tempo a fila é mandada com o app aberto.
  final Duration intervalo;

  /// Eventos que não viram linha no banco; só ficam nos passos do erro.
  final Set<String> soPassos;

  /// Eventos que só viram linha quando o resultado não é `ok`.
  final Set<String> soSeFalhar;

  static const padrao = ConfigLog();

  static ConfigLog deJson(Object? j) {
    if (j is! Map) return padrao;
    final lote = j['lote'];
    final intervalo = j['intervalo_s'];
    Set<String> lista(Object? v, Set<String> seVazio) => v is List && v.isNotEmpty
        ? {for (final e in v) '$e'}
        : seVazio;
    return ConfigLog(
      ativo: j['ativo'] is bool ? j['ativo'] as bool : true,
      lote: lote is num && lote >= 1 && lote <= 500 ? lote.toInt() : 50,
      intervalo: intervalo is num && intervalo >= 10 && intervalo <= 3600
          ? Duration(seconds: intervalo.toInt())
          : const Duration(seconds: 180),
      soPassos: lista(j['so_passos'], RegistroLog.soPassosPadrao),
      soSeFalhar: lista(j['so_se_falhar'], RegistroLog.soSeFalharPadrao),
    );
  }
}

/// Atalhos para qualquer tela registrar sem saber de onde vem a instância.
void registrar(String evento,
        {String? chave,
        String resultado = 'ok',
        String? codigo,
        Map<String, Object?>? dados}) =>
    unawaited(RegistroLog.atual?.evento(evento,
        chave: chave, resultado: resultado, codigo: codigo, dados: dados));

void registrarErro(FalhaApp falha,
        {String? tela, bool mostrado = true, String? pilha}) =>
    unawaited(RegistroLog.atual
        ?.erro(falha, tela: tela, mostrado: mostrado, pilha: pilha));

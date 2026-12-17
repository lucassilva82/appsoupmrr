import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' show IOStreamedResponse;

import '../ambiente_app.dart';
import 'cliente_http.dart' show ClienteHttpApp;
import '../erros/falha_app.dart';

/// Cliente HTTP único do app (docs/SOUPM_2_2.md §9.1).
///
/// Toda chamada à API passa por aqui, e toda falha sai como [FalhaApp] com o
/// prefixo do módulo, nunca como exceção crua. Também manda versão e
/// plataforma do app em todo pedido, para o servidor e o painel saberem quem
/// está em cada versão.
///
/// A conexão não é desta classe: o `main` roda o app dentro de
/// `http.runWithClient`, então o `http.Client()` criado aqui já é o cliente
/// compartilhado do app (`ClienteHttpApp`), ou o fictício no modo vitrine.
/// Criar vários `ApiClient` não cria mais vários pools
/// (docs/CARGA_DO_APP.md 2.1).
class ApiClient {
  ApiClient({
    http.Client? cliente,
    this.tempoLimite = const Duration(seconds: 15),
    Future<bool> Function()? temInternet,
  })  : _cliente = cliente,
        _temInternet = temInternet ?? _internetPorDns;

  final http.Client? _cliente;

  /// Padrão do §9.1; o `app_config` (`rede.timeout_s`) pode trocar.
  Duration tempoLimite;
  final Future<bool> Function() _temInternet;

  // Criado uma vez, já dentro da zona do `main` (modo vitrine incluído).
  late final http.Client _c = _cliente ?? http.Client();

  Map<String, String> get _cabecalhos => {
        'X-App-Versao': AmbienteApp.versao,
        'X-App-Build': AmbienteApp.build,
        'X-App-Plataforma': AmbienteApp.plataforma,
      };

  /// GET que espera JSON. [prefixo] é o do módulo (`CC`, `CT`…).
  Future<dynamic> getJson(Uri url, {required String prefixo}) =>
      _enviar(prefixo, () async => http.Request('GET', url)..headers.addAll(_cabecalhos));

  /// POST de formulário que espera JSON. Dado do militar vai sempre no corpo,
  /// nunca na URL (§12.1).
  /// [repetir] false para o pedido que grava algo que dói duas vezes (emitir
  /// certidão, enviar feedback): aí vale mais falhar do que arriscar duplicar.
  Future<dynamic> postJson(
    Uri url, {
    required String prefixo,
    Map<String, String>? campos,
    bool repetir = true,
  }) =>
      _enviar(prefixo, () async {
        final pedido = http.Request('POST', url)..headers.addAll(_cabecalhos);
        if (campos != null) pedido.bodyFields = campos;
        return pedido;
      }, repetir: repetir);

  /// POST com corpo JSON (lotes do log, por exemplo).
  Future<dynamic> postCorpoJson(
    Uri url, {
    required String prefixo,
    required Object corpo,
  }) =>
      _enviar(prefixo, () async => _pedidoJson(url, corpo));

  /// POST com corpo JSON que aproveita a cópia guardada: manda o último
  /// [etag] em `If-None-Match` e, se o servidor responder 304, devolve
  /// [RespostaComEtag.naoMudou] sem corpo (o `app_config`, §5.3).
  Future<RespostaComEtag> postCorpoJsonComEtag(
    Uri url, {
    required String prefixo,
    required Object corpo,
    String? etag,
  }) async {
    final resposta = await _pedir(
        prefixo,
        () async => _pedidoJson(url, corpo,
            extras: {if (etag != null) 'If-None-Match': etag}),
        aceita304: true);
    if (resposta.statusCode == 304) {
      return RespostaComEtag(naoMudou: true, etag: etag);
    }
    return RespostaComEtag(
        json: _decodificar(prefixo, resposta), etag: resposta.headers['etag']);
  }

  /// POST multipart com arquivos (anexos do feedback). [tempo] maior que o
  /// padrão, porque vídeo em rede móvel demora.
  Future<dynamic> postMultipart(
    Uri url, {
    required String prefixo,
    required Map<String, String> campos,
    List<({String caminho, String nome})> arquivos = const [],
    Duration tempo = const Duration(seconds: 120),
    bool repetir = false,
  }) async =>
      _enviar(prefixo, () async {
        final pedido = http.MultipartRequest('POST', url)
          ..headers.addAll(_cabecalhos)
          ..fields.addAll(campos);
        for (final a in arquivos) {
          pedido.files.add(await http.MultipartFile.fromPath(
              'anexos[]', a.caminho,
              filename: a.nome));
        }
        return pedido;
      }, tempo: tempo, repetir: repetir);

  /// Pedido a uma API que responde erro com corpo JSON e status HTTP próprio
  /// (401, 422, 503…), como a API móvel do SISCHAMADOS: o status vem junto e
  /// quem chama decide pelo corpo. Falha de rede continua virando [FalhaApp].
  /// [json] manda corpo JSON; [campos]/[arquivos], multipart.
  Future<({int status, dynamic corpo})> requisicao(
    String metodo,
    Uri url, {
    required String prefixo,
    Map<String, String> cabecalhos = const {},
    Object? json,
    Map<String, String>? campos,
    List<({String caminho, String nome})> arquivos = const [],
    Duration? tempo,
  }) async {
    final resposta = await _pedir(prefixo, () async {
      final h = {..._cabecalhos, ...cabecalhos};
      if (campos != null || arquivos.isNotEmpty) {
        final pedido = http.MultipartRequest(metodo, url)
          ..headers.addAll(h)
          ..fields.addAll(campos ?? const {});
        for (final a in arquivos) {
          pedido.files.add(await http.MultipartFile.fromPath('anexos[]', a.caminho, filename: a.nome));
        }
        return pedido;
      }
      final pedido = http.Request(metodo, url)..headers.addAll(h);
      if (json != null) {
        pedido.headers['Content-Type'] = 'application/json; charset=utf-8';
        pedido.body = jsonEncode(json);
      }
      return pedido;
    }, aceitaErroHttp: true, tempo: tempo);
    return (status: resposta.statusCode, corpo: _decodificar(prefixo, resposta));
  }

  http.Request _pedidoJson(Uri url, Object corpo,
      {Map<String, String> extras = const {}}) {
    return http.Request('POST', url)
      ..headers.addAll({
        ..._cabecalhos,
        'Content-Type': 'application/json; charset=utf-8',
        ...extras,
      })
      ..body = jsonEncode(corpo);
  }

  Future<dynamic> _enviar(
          String prefixo, Future<http.BaseRequest> Function() montar,
          {Duration? tempo, bool repetir = true}) async =>
      _decodificar(prefixo,
          await _pedir(prefixo, montar, tempo: tempo, repetir: repetir));

  Future<http.Response> _pedir(
      String prefixo, Future<http.BaseRequest> Function() montar,
      {bool aceita304 = false,
      bool aceitaErroHttp = false,
      Duration? tempo,
      bool repetir = true}) async {
    final http.Response resposta;
    try {
      final pedido = await montar();
      // A repetição da conexão morta mora no cliente compartilhado, que é
      // por onde passa o app inteiro — inclusive as chamadas que não usam
      // esta classe. Aqui só se diz se este pedido pode ser repetido.
      if (repetir) {
        pedido.headers[ClienteHttpApp.cabecalhoRepetir] = '1';
      }
      resposta = await _enviarComPrazo(pedido, tempo ?? tempoLimite);
    } on TimeoutException catch (e) {
      throw FalhaApp.lento(prefixo, detalhe: '$e');
    } on HandshakeException catch (e) {
      throw FalhaApp.conexaoSegura(prefixo, detalhe: '$e');
    } on SocketException catch (e) {
      throw await _semConexao(prefixo, e);
    } on http.ClientException catch (e) {
      throw await _semConexao(prefixo, e);
    }

    if (resposta.statusCode != 200 &&
        !(aceita304 && resposta.statusCode == 304) &&
        !(aceitaErroHttp && resposta.statusCode >= 200 && resposta.statusCode < 600 &&
            (resposta.headers['content-type'] ?? '').contains('json'))) {
      throw FalhaApp.httpStatus(prefixo, resposta.statusCode,
          detalhe: 'HTTP ${resposta.statusCode}');
    }
    return resposta;
  }

  /// Manda o pedido com prazo e, se o prazo estourar, **derruba a conexão**.
  ///
  /// Por que não basta `.timeout()` (docs/CARGA_DO_APP.md 2.5): no Dart ele
  /// abandona o Future, mas o pedido continua em pé. A conexão fica aberta
  /// esperando uma resposta que ninguém mais vai ler, e do outro lado ela
  /// ocupa um dos 150 atendimentos do Apache até o `Timeout` do servidor, que
  /// é de 300 s (medido em 16/12/2026) — vinte vezes o nosso prazo. É
  /// exatamente a conexão presa do APRENDIZADOS §59.
  ///
  /// Aqui, quando o prazo estoura, o pedido abandonado é encadeado a
  /// [_derrubar]: assim que a resposta chegar, o socket é tirado do pool e
  /// destruído, em vez de voltar para ser reusado.
  Future<http.Response> _enviarComPrazo(
      http.BaseRequest pedido, Duration prazo) async {
    final envio = _c.send(pedido);
    final http.StreamedResponse fluxo;
    try {
      fluxo = await envio.timeout(prazo);
    } on TimeoutException {
      unawaited(envio.then(_derrubar, onError: (_) {}));
      rethrow;
    }
    // O corpo também tem prazo: resposta que começa e não termina prende a
    // conexão do mesmo jeito.
    try {
      return await http.Response.fromStream(fluxo).timeout(prazo);
    } on TimeoutException {
      _derrubar(fluxo);
      rethrow;
    }
  }

  /// Fecha a conexão de uma resposta que ninguém vai ler.
  static void _derrubar(http.StreamedResponse r) {
    if (r is IOStreamedResponse) {
      unawaited(r
          .detachSocket()
          .then((s) => s.destroy(), onError: (Object _) {}));
      return;
    }
    // Sem socket por baixo (modo vitrine, testes): só esvazia o fluxo.
    unawaited(r.stream.drain<void>().catchError((Object _) {}));
  }

  dynamic _decodificar(String prefixo, http.Response resposta) {
    try {
      return jsonDecode(utf8.decode(resposta.bodyBytes));
    } catch (e) {
      throw FalhaApp.respostaInvalida(prefixo, detalhe: 'não é JSON: $e');
    }
  }

  /// Distingue "aparelho sem internet" de "nosso servidor fora do ar".
  Future<FalhaApp> _semConexao(String prefixo, Object e) async =>
      await _temInternet()
          ? FalhaApp.servidorFora(prefixo, detalhe: '$e')
          : FalhaApp.semInternet(prefixo, detalhe: '$e');

  // Só para testar "sem internet" no simulador, que usa a rede do Mac.
  static const _hostTeste =
      String.fromEnvironment('HOST_TESTE_INTERNET', defaultValue: 'google.com');

  static Future<bool> _internetPorDns() async {
    try {
      final r = await InternetAddress.lookup(_hostTeste)
          .timeout(const Duration(seconds: 4));
      return r.isNotEmpty && r.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }
}

/// Resultado de [ApiClient.postCorpoJsonComEtag].
class RespostaComEtag {
  const RespostaComEtag({this.naoMudou = false, this.json, this.etag});

  /// O servidor respondeu 304: vale a cópia guardada.
  final bool naoMudou;
  final dynamic json;
  final String? etag;
}

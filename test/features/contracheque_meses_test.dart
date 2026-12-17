import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:projetonovo/core/erros/falha_app.dart';
import 'package:projetonovo/core/rede/api_client.dart';
import 'package:projetonovo/features/contracheque/meses_repositorio.dart';

void main() {
  final url = Uri.parse('https://exemplo/contracheque_meses.php');

  MesesContrachequeRepositorio repo(
      Future<http.Response> Function(http.Request) responder) =>
      MesesContrachequeRepositorio(
          api: ApiClient(cliente: MockClient(responder)), url: url);

  test('um pedido só, e o CPF não viaja nele', () async {
    var pedidos = 0;
    String? corpo;
    final r = repo((req) async {
      pedidos++;
      corpo = req.body;
      return http.Response('{"code":1,"data":[]}', 200,
          headers: {'content-type': 'application/json'});
    });

    await r.listar('12345678909', '2026', matricula: '1234567', senhaMd5: 'abc');

    expect(pedidos, 1, reason: 'eram dois endereços, um por fonte da folha');
    expect(corpo, contains('matricula=1234567'));
    expect(corpo, contains('ano=2026'));
    expect(corpo, isNot(contains('12345678909')),
        reason: 'a API lê o CPF do SIGRH pela matrícula (SOUPM_2_2 §12.3)');
  });

  test('monta os dois tipos, que é como o app sabe a quem pedir o mês',
      () async {
    final r = repo((req) async => http.Response('''
      {"code":1,"data":[
        {"tipo":"B","mes":11,"mes_extenso":"Novembro","ano":2026,
         "relacaotrabalho":"MILITAR","folha":"FOLHA NORMAL",
         "matricula":"0159975-5-01","cod_provento":"0"},
        {"tipo":"A","mes":7,"mes_extenso":"Julho","ano":2025,
         "relacaotrabalho":"POLICIA MILITAR - EFETIVO",
         "folha":"POLICIA MILITAR - EFETIVO","matricula":"159975","cod_provento":"1"}
      ]}''', 200, headers: {'content-type': 'application/json'}));

    final lista = await r.listar('12345678909', '2026',
        matricula: '1234567', senhaMd5: 'abc');

    expect(lista.length, 2);
    expect(lista.first.tipo, 'B');
    expect(lista.first.mes, '11');
    expect(lista.first.mesExtenso, 'Novembro');
    expect(lista.first.folha, 'FOLHA NORMAL');
    expect(lista.first.cpf, '12345678909', reason: 'as telas ainda o usam');
    expect(lista.last.tipo, 'A');
    expect(lista.last.codProvento, '1');
    expect(lista.last.ano, '2025');
  });

  test('recusa da API vira falha explicada, com código', () async {
    final r = repo((req) async => http.Response(
        '{"code":0,"erro":"SESSAO_INVALIDA","message":"Saia e entre de novo."}',
        200,
        headers: {'content-type': 'application/json'}));

    await expectLater(
        r.listar('1', '2026', matricula: '1', senhaMd5: 'a'),
        throwsA(isA<FalhaApp>()
            .having((f) => f.codigo, 'codigo', 'CC-SESSAO-INVALIDA')
            .having((f) => f.texto, 'texto', contains('Saia e entre de novo'))));
  });

  test('sem sessão, não sai pedido nenhum', () async {
    var pedidos = 0;
    final r = repo((req) async {
      pedidos++;
      return http.Response('{"code":1,"data":[]}', 200);
    });

    await expectLater(
        r.listar('1', '2026', matricula: '', senhaMd5: ''),
        throwsA(isA<FalhaApp>()
            .having((f) => f.codigo, 'codigo', 'CC-SESSAO-INVALIDA')));
    expect(pedidos, 0);
  });

  test('lista vazia é lista vazia, não erro', () async {
    final r = repo((req) async => http.Response('{"code":1,"data":[]}', 200,
        headers: {'content-type': 'application/json'}));
    expect(await r.listar('1', '2020', matricula: '1', senhaMd5: 'a'), isEmpty);
  });
}

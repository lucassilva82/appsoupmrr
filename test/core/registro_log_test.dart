import 'package:flutter_test/flutter_test.dart';
import 'package:projetonovo/core/erros/falha_app.dart';
import 'package:projetonovo/core/log/registro_log.dart';

class _ArmazemMemoria implements ArmazemLog {
  List<Map<String, Object?>> fila = [];
  @override
  Future<List<Map<String, Object?>>> ler() async => List.of(fila);
  @override
  Future<void> gravar(List<Map<String, Object?>> itens) async =>
      fila = List.of(itens);
}

void main() {
  late _ArmazemMemoria armazem;
  late List<List<Map<String, Object?>>> enviados;
  var falharEnvio = false;

  RegistroLog novo({int limite = 500, int lote = 50, ConfigLog? config}) =>
      RegistroLog(
        armazem: armazem,
        enviar: (itens) async {
          if (falharEnvio) {
            throw const FalhaApp(
                codigo: 'LOG-REDE',
                origem: OrigemFalha.rede,
                titulo: 't',
                texto: 't');
          }
          enviados.add(itens);
        },
        matricula: () => '1234567',
        limite: limite,
        config: config ?? ConfigLog(lote: lote),
      );

  setUp(() {
    armazem = _ArmazemMemoria();
    enviados = [];
    falharEnvio = false;
  });

  test('evento entra na fila com o nome, a chave, o resultado e quem fez',
      () async {
    final log = novo();
    // `funcao.tocar`, e não `tela.abrir`: este último passou a ser só passo
    // em 16/12/2026 (docs/CARGA_DO_APP.md 2.3).
    await log.evento('funcao.tocar', chave: 'rh.contracheques');
    final item = armazem.fila.single;
    expect(item['tipo'], 'evento');
    expect(item['evento'], 'funcao.tocar');
    expect(item['chave'], 'rh.contracheques');
    expect(item['resultado'], 'ok');
    expect(item['matricula'], '1234567');
    expect(item['aparelho_id'], isNotNull);
    expect(item['sessao_id'], isNotNull);
    expect(item['ocorrido_em'], isNotNull);
  });

  test('erro guarda o código e o detalhe técnico', () async {
    final log = novo();
    await log.erro(FalhaApp.lento('CC', detalhe: 'timeout 15s'),
        tela: 'rh.contracheques');
    final item = armazem.fila.single;
    expect(item['tipo'], 'erro');
    expect(item['codigo'], 'CC-LENTO');
    expect(item['modulo'], 'CC');
    expect(item['tela'], 'rh.contracheques');
    expect(item['mensagem'], 'timeout 15s');
  });

  test('nunca guarda dado sensível nos dados extras', () async {
    final log = novo();
    await log.evento('conta.senha_alterar', dados: {
      'senha': 'x',
      'senha_md5': 'y',
      'cpf': '123',
      'token': 'z',
      'valor_liquido': '4812.37',
      'mes': '09',
    });
    expect(armazem.fila.single['dados'], {'mes': '09'});
  });

  test('a fila guarda no máximo o limite, saindo os mais antigos', () async {
    final log = novo(limite: 3);
    for (var i = 1; i <= 5; i++) {
      await log.evento('teste.n', dados: {'n': '$i'});
    }
    expect(armazem.fila.map((e) => (e['dados'] as Map)['n']), ['3', '4', '5']);
  });

  test('enviar manda um lote e tira da fila só o que foi aceito', () async {
    final log = novo(lote: 2);
    for (var i = 1; i <= 3; i++) {
      await log.evento('teste.n', dados: {'n': '$i'});
    }
    await log.enviar();
    expect(enviados.single.length, 2);
    expect(armazem.fila.length, 1);
  });

  test('sem rede, nada se perde e o erro do envio não vira log', () async {
    final log = novo();
    await log.evento('app.abrir');
    falharEnvio = true;
    await log.enviar();
    expect(armazem.fila.length, 1);
    expect(armazem.fila.single['evento'], 'app.abrir');
  });

  test('ir para o fundo e sair da tela não viram linha, só passos', () async {
    final log = novo();
    await log.evento('app.fundo');
    await log.evento('tela.sair', chave: 'rh.contracheques');
    expect(armazem.fila, isEmpty);
    expect(log.passos.map((p) => p['evento']), ['app.fundo', 'tela.sair']);
  });

  test('o erro leva os últimos 20 passos, sem os dados extras', () async {
    final log = novo();
    for (var i = 1; i <= 25; i++) {
      await log.evento('tela.abrir', chave: 'rh.n$i', dados: {'mes': '09'});
    }
    await log.erro(FalhaApp.lento('CC', detalhe: 'timeout 15s'));
    final passos = armazem.fila.last['passos'] as List;
    expect(passos.length, RegistroLog.maxPassos);
    expect((passos.first as Map)['chave'], 'rh.n6');
    expect((passos.last as Map)['chave'], 'rh.n25');
    expect((passos.last as Map).containsKey('dados'), isFalse);
  });
  // ── docs/CARGA_DO_APP.md 2.3 e 2.4 ───────────────────────────────────────

  test('tela.abrir e o popup do comunicado só viram passo, nunca linha',
      () async {
    final log = novo();
    await log.evento('tela.abrir', chave: 'rh.contracheques');
    await log.evento('comunicado.popup_fechar', dados: {'id': 7});
    await log.evento('funcao.tocar', chave: 'rh.contracheques');
    expect(armazem.fila.map((e) => e['evento']), ['funcao.tocar'],
        reason: 'eram 19,1% e 1,0% dos registros, e o painel já conta a '
            'escolha do militar pelo funcao.tocar');
    expect(log.passos.length, 3, reason: 'nos passos do erro continuam');
  });

  test('o Face ID que funcionou CONTINUA virando linha: o painel conta ele',
      () async {
    // Chegou a ser cortado em 16/12/2026 por ser 18,5% dos registros, e era
    // o corte errado: o indicador "Com biometria" do painel conta militares
    // distintos com este evento em 30 dias (Indicadores.php). Guardando só a
    // falha, ele passaria a contar quem tem problema com o Face ID, e cairia
    // sem dar erro nenhum.
    final log = novo();
    await log.evento('sessao.biometria', dados: {'metodo': 'face_id'});
    expect(armazem.fila.length, 1);
    expect(armazem.fila.single['evento'], 'sessao.biometria');
    expect(armazem.fila.single['resultado'], 'ok');
  });

  test('o painel ainda pode cortar um evento assim, sem versão nova do app',
      () async {
    final log = novo(config: const ConfigLog(soSeFalhar: {'sessao.biometria'}));
    await log.evento('sessao.biometria');
    expect(armazem.fila, isEmpty);

    await log.evento('sessao.biometria', resultado: 'falhou', codigo: 'LG-BIO');
    expect(armazem.fila.single['codigo'], 'LG-BIO');
  });

  test('desligado no painel, nem evento nem erro são gravados', () async {
    final log = novo(config: const ConfigLog(ativo: false));
    await log.evento('funcao.tocar', chave: 'rh.certidoes');
    await log.erro(FalhaApp.lento('CC'));
    expect(armazem.fila, isEmpty);
    expect(log.passos.length, 1, reason: 'a tela de erro ainda mostra o caminho');
  });

  test('enviar(minimo:) não abre pedido para entregar um registro só',
      () async {
    final log = novo();
    await log.evento('app.abrir');
    await log.enviar(minimo: 2);
    expect(enviados, isEmpty);
    expect(armazem.fila.length, 1, reason: 'fica para o relógio ou o fundo');

    await log.evento('funcao.tocar', chave: 'rh.ferias');
    await log.enviar(minimo: 2);
    expect(enviados.single.length, 2);
  });

  test('o painel manda lote, intervalo, liga/desliga e as duas listas', () {
    final c = ConfigLog.deJson({
      'ativo': false,
      'lote': 120,
      'intervalo_s': 600,
      'so_passos': ['x.y'],
      'so_se_falhar': ['a.b', 'c.d'],
    });
    expect(c.ativo, isFalse);
    expect(c.lote, 120);
    expect(c.intervalo, const Duration(seconds: 600));
    expect(c.soPassos, {'x.y'});
    expect(c.soSeFalhar, {'a.b', 'c.d'});
  });

  test('configuração ausente ou fora da faixa cai no padrão do app', () {
    for (final j in <Object?>[
      null,
      'nao é mapa',
      {'lote': 0, 'intervalo_s': 1},
      {'lote': 9999, 'intervalo_s': 99999},
      {'so_passos': <Object?>[], 'so_se_falhar': <Object?>[]},
    ]) {
      final c = ConfigLog.deJson(j);
      expect(c.ativo, isTrue);
      expect(c.lote, 50);
      expect(c.intervalo, const Duration(seconds: 180),
          reason: 'o padrão do app é 180 s desde 16/12/2026 (era 30)');
      expect(c.soPassos, RegistroLog.soPassosPadrao);
      expect(c.soSeFalhar, RegistroLog.soSeFalharPadrao);
      expect(c.soSeFalhar, isEmpty,
          reason: 'nada é cortado por padrão: evento de volume alto pode ter '
              'dono no painel');
    }
  });

  test('o que está em produção hoje é lido sem susto', () {
    // soupm_config.log, lido do banco em 16/12/2026.
    final c = ConfigLog.deJson({'lote': 50, 'ativo': true, 'intervalo_s': 30});
    expect(c.ativo, isTrue);
    expect(c.lote, 50);
    expect(c.intervalo, const Duration(seconds: 30),
        reason: 'o painel manda, mesmo quando o valor dele é o antigo');
  });

  test('aplicar troca a configuração em uso', () async {
    final log = novo();
    await log.evento('tela.abrir', chave: 'x');
    expect(armazem.fila, isEmpty);

    log.aplicar(const ConfigLog(soPassos: {}, soSeFalhar: {}));
    await log.evento('tela.abrir', chave: 'x');
    await log.evento('sessao.biometria');
    expect(armazem.fila.length, 2,
        reason: 'o painel pode voltar atrás sem versão nova do app');
  });
}

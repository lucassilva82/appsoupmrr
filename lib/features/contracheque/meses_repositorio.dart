import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../core/enderecos.dart';
import '../../core/erros/falha_app.dart';
import '../../core/rede/api_client.dart';
import '../../core/sessao/sessao.dart';
import '../../models/meses_contracheque_model.dart';

/// A lista de meses com contracheque, de uma fonte só (docs/CARGA_DO_APP.md,
/// fase 1.1).
///
/// Antes o app pedia a mesma lista a dois endereços, um por fonte da folha, e
/// juntava as duas respostas no aparelho — dois pedidos por abertura, e no ano
/// corrente um deles sempre voltava vazio, porque a fonte antiga para em 2025.
/// Agora quem junta é o `contracheque_meses.php`, que conhece o alcance de
/// cada fonte; o app só pede.
///
/// Por que a regra não podia ficar aqui: em 2025 as duas fontes **se
/// completam** (a antiga tem janeiro a julho, a nova de agosto em diante — a
/// troca de sistema foi em agosto), então "só consulta a antiga se a nova vier
/// vazia" faria o militar perder metade do ano. E o limite muda sozinho: em
/// 2027 a antiga nunca mais terá nada.
///
/// O CPF não vai no pedido: a API o lê do SIGRH pela matrícula autenticada
/// (docs/SOUPM_2_2.md §12.3).
class MesesContrachequeRepositorio {
  MesesContrachequeRepositorio({required this.api, Uri? url})
      : url = url ?? Uri.parse('$urlSigrh/contracheque_meses.php');

  final ApiClient api;
  final Uri url;

  static const prefixo = 'CC';

  /// [cpf] só preenche o modelo, para as telas que ainda o usam nas chamadas
  /// seguintes; ele não viaja no pedido.
  Future<List<MesesContracheque>> listar(String cpf, String ano,
      {String? matricula, String? senhaMd5}) async {
    final m = matricula ?? Sessao.matriculaAtual;
    final s = senhaMd5 ?? await _senhaDaSessao();
    if (m == null || m.isEmpty || s == null || s.isEmpty) {
      throw FalhaApp.daApi(prefixo, 'SESSAO_INVALIDA',
          'Sua sessão não vale mais. Saia e entre de novo no app.');
    }

    final j = await api
        .postJson(url, prefixo: prefixo, campos: {'matricula': m, 'senha': s, 'ano': ano});
    if (j is! Map) {
      throw FalhaApp.respostaInvalida(prefixo,
          detalhe: 'contracheque_meses.php não devolveu objeto');
    }
    if (j['code'] != 1) {
      throw FalhaApp.daApi(
          prefixo, '${j['erro'] ?? 'ERRO_SERVIDOR'}', j['message'] as String?);
    }

    final dados = j['data'];
    if (dados is! List) return const [];
    return [
      for (final e in dados)
        if (e is Map)
          MesesContracheque(
            tipo: '${e['tipo'] ?? 'B'}',
            codProvento: '${e['cod_provento'] ?? '0'}',
            mes: '${e['mes'] ?? ''}',
            mesExtenso: '${e['mes_extenso'] ?? ''}',
            relacaoTrabalho: '${e['relacaotrabalho'] ?? ''}',
            folha: '${e['folha'] ?? ''}',
            matricula: '${e['matricula'] ?? ''}',
            cpf: cpf,
            ano: '${e['ano'] ?? ano}',
          ),
    ];
  }

  static Future<String?> _senhaDaSessao() async {
    final s = await Sessao.instancia.senha();
    return s == null || s.isEmpty ? null : md5.convert(utf8.encode(s)).toString();
  }
}

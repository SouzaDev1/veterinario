# VetPro

Aplicativo web instalavel (PWA) para organizar a rotina de veterinarios de
gado leiteiro. O VetPro funciona no navegador e guarda os registros no proprio
aparelho; nao exige login e nao sincroniza dados com a nuvem.

**Site:** https://souzadev1.github.io/veterinario/

## Progresso

- [x] Navegacao inicial: Inicio, Animais, Reproducao, Agenda e Mais.
- [x] Esquema SQLite local para perfis, fazendas, animais, protocolos, etapas,
  inseminacoes, diagnosticos, partos e atendimentos.
- [x] Ciclo reprodutivo: D0/D8/D10 configuraveis, inseminacao, diagnostico,
  previsao de parto e cadastro da cria.
- [x] Agenda local de atendimentos manuais e etapas reprodutivas, com atrasos
  destacados.
- [x] Testes automatizados iniciais para datas, etapas, ciclo reprodutivo e agenda.
- [x] Perfil local do veterinario e cadastro offline de fazendas.
- [x] Cadastro, busca, edicao e arquivamento de animais, com brinco unico por fazenda.
- [x] Banco SQLite no navegador, persistido em IndexedDB para a versao web.
- [x] Site publicado como PWA pelo GitHub Pages.
- [x] Perfil e registros armazenados localmente, sem login ou nuvem.
- [x] Cadastro de estoque por fazenda, entradas e saídas com validação para
  impedir saldo negativo.
- [x] Registro local de tratamentos, cálculo das datas de liberação do leite e
  da carne e baixa transacional quando um item do estoque é usado.
- [x] Baixa transacional de estoque ao registrar etapas reprodutivas e
  inseminações, com seleção do item e quantidade usados.
- [x] Painel inicial com alertas de estoque abaixo do mínimo e carências ativas.
- [x] Assistente local para consultas de animais, reprodução, agenda, estoque,
  tratamentos e carências, com saudações por horário; início de protocolo
  requer confirmação explícita.
- [x] Botão de atualização da PWA aparece somente quando o build publicado é
  diferente da versão aberta e some após recarregar a versão nova.
- [ ] Notificacoes locais para etapas e eventos previstos.
- [x] Relatorios de atendimentos, prenhez (geral, por lote, touro/sêmen e mês),
  protocolos e ficha do animal, exportados como PDF e CSV.
- [ ] Registro de alteracoes, exportacao e exclusao de dados.

O assistente usa consultas predefinidas sobre dados salvos; nao e um modelo
generativo e nao substitui o julgamento clinico do veterinario. Ele nao envia
dados pela internet e nao recomenda tratamentos. Como os dados ficam no
armazenamento local do navegador, limpar os dados do site pode apaga-los. Ainda
nao ha criptografia local, exportacao ou recuperacao de dados.

## Instalar pelo navegador

Abra o site:

**https://souzadev1.github.io/veterinario/**

- **Android:** abra o endereco no Chrome e escolha **Instalar app** ou
  **Adicionar a tela inicial** no menu do navegador.
- **iPhone:** abra no Safari, toque em **Compartilhar** e escolha
  **Adicionar a Tela de Inicio**.
- **Computador:** use o botao/icone de instalacao oferecido pelo navegador.

Depois do primeiro carregamento, a interface pode abrir offline. A PWA recebe
atualizacoes quando o navegador volta a ficar online. Os dados web ficam no
armazenamento local do navegador (SQLite em IndexedDB) e nao sao sincronizados
com outros aparelhos.

## Executar localmente

Instale Flutter **3.44.9** (Dart 3.12.2) seguindo as instrucoes para Windows em
[docs.flutter.dev/get-started/install/windows](https://docs.flutter.dev/get-started/install/windows).
No PowerShell, na pasta deste repositorio, execute:

```powershell
flutter pub get
dart run sqflite_common_ffi_web:setup
flutter run -d chrome --web-port 8080
```

Para validar e gerar os arquivos do site:

```powershell
flutter analyze
flutter test
flutter build web --base-href /veterinario/
```

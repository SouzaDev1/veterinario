# Veterinario

Aplicativo em desenvolvimento para organizar a rotina de veterinarios de gado
leiteiro. O mesmo aplicativo pode ser compilado como APK Android e instalado
como PWA pelo navegador. Este repositorio e publico; qualquer pessoa pode
consultar o codigo.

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
- [ ] Publicacao e instalacao da PWA pelo GitHub Pages.
- [ ] Login individual e isolamento de contas.
- [ ] Notificacoes locais para etapas e eventos previstos.
- [ ] Saude, estoque, relatorios e assistente.
- [ ] Sincronizacao e autenticacao online.
- [ ] Releases estaveis do APK e atalho para buscar atualizacoes no GitHub.

O app ainda nao esta publicado para teste online. O login, sincronizacao entre
aparelhos, notificacoes, saude, estoque, relatorios e assistente ainda nao estao
implementados. Os registros ficam neste dispositivo/navegador e nao substituem
prontuarios oficiais ou o julgamento clinico do veterinario.

## Instalar pelo navegador

Depois que a implantacao do GitHub Pages estiver ativa, abra:

**https://souzadev1.github.io/veterinario/**

- **Android:** abra o endereco no Chrome e escolha **Instalar app** ou
  **Adicionar a tela inicial** no menu do navegador.
- **iPhone:** abra no Safari, toque em **Compartilhar** e escolha
  **Adicionar a Tela de Inicio**.
- **Computador:** use o botao/icone de instalacao oferecido pelo navegador.

Como no Meu Rebanho, a PWA recebe atualizacoes quando o navegador volta a ficar
online e carrega a versao publicada. Depois do primeiro carregamento completo,
a interface e os arquivos do app ficam em cache para abrir offline. Os dados
web ficam no armazenamento local do navegador (SQLite em IndexedDB). Eles nao
sao compartilhados com o APK nem sincronizados com outros aparelhos; limpar os
dados do navegador pode apaga-los.

## Instalar as ferramentas

Instale o Flutter SDK seguindo as instrucoes para Windows em
[docs.flutter.dev/get-started/install/windows](https://docs.flutter.dev/get-started/install/windows).
Use Flutter **3.44.9** (Dart 3.12.2) para reproduzir a mesma versao usada no
build do GitHub.
Instale tambem o Android Studio e, no SDK Manager, as ferramentas de compilacao
do Android. Depois, abra PowerShell na pasta deste repositorio e execute:

```powershell
flutter doctor
flutter create --platforms=android,ios,web --org com.veterinario --project-name veterinario .
flutter pub get
dart run sqflite_common_ffi_web:setup
flutter test
flutter run -d chrome --web-port 8080
```

O comando `flutter create` prepara os projetos nativos Android e iOS locais;
ele nao apaga o codigo de `lib/`. Um Mac com Xcode e necessario para compilar ou
instalar a versao iOS em um aparelho. Para executar no Android, use
`flutter run` com um aparelho ou emulador conectado.

## Baixar o APK Android de desenvolvimento

Cada atualizacao enviada a branch principal executa testes, gera o APK de
desenvolvimento e publica a versao web pelo GitHub Actions. Para testar o APK:

1. Abra a aba **Actions** em
   [github.com/SouzaDev1/veterinario/actions](https://github.com/SouzaDev1/veterinario/actions).
2. Selecione a execucao mais recente que terminou com sucesso.
3. Baixe o artefato **veterinario-debug-apk** e extraia `app-debug.apk`.
4. Transfira o arquivo ao Android e autorize a instalacao do aplicativo quando
   o telefone pedir.

Esse APK e gratuito e serve para testes; nao e uma versao final de loja. O
artefato fica disponivel por 30 dias. O Android pode exibir um aviso de
instalacao por ser um app baixado fora da Play Store. Releases permanentes,
atualizacao no app e assinatura estavel ainda serao configurados; nao instale
uma versao de teste com dados que nao possa perder.

## Validar localmente

```powershell
flutter analyze
flutter test
flutter build apk --debug
flutter build web --base-href /veterinario/
```

O APK local fica em `build\app\outputs\flutter-apk\app-debug.apk`.

## Privacidade e contas

Este primeiro incremento ainda nao implementa login, criptografia do banco,
sincronizacao ou os fluxos de consentimento e exportacao/exclusao da conta.
Cadastre somente dados de teste ate essas protecoes serem implementadas.

## iOS

O projeto tambem prepara um destino iOS, mas baixar codigo do GitHub nao instala
um app em um iPhone. Compilar exige macOS e Xcode; instalar ou distribuir em
aparelhos exige assinatura Apple. As opcoes de distribuicao serao definidas
antes de publicar uma versao iOS.

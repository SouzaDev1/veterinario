# Veterinario

Aplicativo em desenvolvimento para organizar a rotina de veterinarios de gado
leiteiro. Este repositorio e publico; qualquer pessoa pode consultar o codigo.

## Progresso

- [x] Navegacao inicial: Inicio, Animais, Reproducao, Agenda e Mais.
- [x] Esquema SQLite local para perfis, fazendas, animais, protocolos, etapas,
  inseminacoes, diagnosticos, partos e atendimentos.
- [x] Calculos de D0, D8 e D10 com intervalos configuraveis e estados das etapas.
- [x] Testes automatizados iniciais para datas e estados do protocolo.
- [x] Perfil local do veterinario e cadastro offline de fazendas.
- [x] Cadastro, busca, edicao e arquivamento de animais, com brinco unico por fazenda.
- [ ] Login individual e isolamento de contas.
- [ ] Ciclo reprodutivo completo com agenda e notificacoes locais.
- [ ] Saude, estoque, relatorios e assistente.
- [ ] Sincronizacao e autenticacao online.
- [ ] Releases estaveis do APK e atalho para buscar atualizacoes no GitHub.

O assistente, a navegacao e o banco ainda sao uma base inicial: telas de
cadastro, login, sincronizacao, notificacoes reais e as outras funcoes ainda
nao foram implementadas. Nao use esta versao para tomar decisoes clinicas ou
substituir registros oficiais.

## Instalar as ferramentas

Instale o Flutter SDK seguindo as instrucoes para Windows em
[docs.flutter.dev/get-started/install/windows](https://docs.flutter.dev/get-started/install/windows).
Use Flutter **3.44.9** para reproduzir a mesma versao usada no build do GitHub.
Instale tambem o Android Studio e, no SDK Manager, as ferramentas de compilacao
do Android. Depois, abra PowerShell na pasta deste repositorio e execute:

```powershell
flutter doctor
flutter create --platforms=android,ios --org com.veterinario --project-name veterinario .
flutter pub get
flutter test
flutter run
```

O comando `flutter create` prepara os projetos nativos Android e iOS locais;
ele nao apaga o codigo de `lib/`. Um Mac com Xcode e necessario para compilar ou
instalar a versao iOS em um aparelho.

## Baixar o APK Android de desenvolvimento

Cada atualizacao enviada a branch principal executa testes e gera um APK
de desenvolvimento no GitHub Actions. Para testar a versao mais recente:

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

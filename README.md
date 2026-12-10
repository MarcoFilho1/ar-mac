# ar-mac

App nativo para macOS que controla um ar-condicionado LG ThinQ pela barra de menus.

## O que faz

- Mostra um floco na barra de menus: aceso com o ar ligado, apagado com o ar desligado. O menu tem o controle do dia a dia: ligar, desligar, temperatura, modo e ventilação.
- Abre uma janela completa (⌘O) com Energia, Timers, Presets e Ajustes.
- Mostra o gasto de energia em R$: hoje, total do mês, projeção do mês e comparação entre dias e meses.
- Oferece "desligar daqui a X min". O app converte o pedido em um timer por horário, que o próprio ar guarda.

## Requisitos

- macOS 14 ou mais novo.
- Mac com Apple Silicon.
- Ar-condicionado LG já conectado ao app LG ThinQ.
- Um token pessoal da LG (Personal Access Token).

## Como criar o token

1. Abra https://connect-pat.lgthinq.com e entre com a conta LG do ThinQ.
2. Crie um token pessoal com acesso aos aparelhos.
3. Copie o token e cole só na tela de configuração do ar-mac.

ATENÇÃO: o token dá controle sobre o seu aparelho. Não cole o token em nenhum outro lugar, nem em chat, e-mail ou arquivo. O ar-mac guarda o token no Keychain do macOS.

## Instalar

Execute no Terminal, dentro da pasta do projeto:

```
scripts/instalar.sh
```

O script compila o app, encerra a cópia instalada, copia o app para `/Applications/ar-mac.app`, confere a assinatura e abre o app. Use `ARMAC_SEM_BUILD=1` para pular a compilação. Use `ARMAC_SEM_ABRIR=1` para não abrir o app no fim.

## Modo demonstração

O modo demonstração usa dados embutidos e não fala com a LG. Monte o app com `scripts/build-app.sh` e execute:

```
open --env ARMAC_DEMO=1 build/ar-mac.app
```

## Linha de comando

A ferramenta `armac-cli` lê o estado do ar. Ela lê o token do item `lg-thinq-pat` do Keychain. Se o item não existir, crie o item com este comando. Com `-w` como a última opção, o `security` pede o token duas vezes sem mostrar o que você digita ou cola:

```
security add-generic-password -s lg-thinq-pat -a "$USER" -w
```

Depois execute:

```
swift run armac-cli estado
```

## Limites

O modelo e a API da LG impõem estes limites.

- A API aceita um recurso por comando. Um preset envia vários comandos, e o ar apita algumas vezes.
- A ventilação tem Nível 1 a 5 e Automática.
- A API não aceita o timer de sono. O preset Sono usa "desligar daqui a 8 h".
- Com o ar desligado, o aparelho aceita só ligar e timers.
- Os timers são de execução única.

Estes recursos ficam só no app LG ThinQ do celular:

- programação que se repete (por exemplo, todo dia às 22h);
- kW Manager;
- Manutenção;
- Dormir+;
- posição fixa da aleta;
- bipe;
- consumo de energia por hora.

## Desenvolvimento

Execute os testes com:

```
scripts/test.sh
```

## Créditos

Estes projetos serviram de referência para a API da LG:

- [gabrielcs-aero/lg-ac-desktop](https://github.com/gabrielcs-aero/lg-ac-desktop) (licença MIT).
- [thinqconnect](https://github.com/thinq-connect/pythinqconnect), biblioteca oficial da LG (licença Apache-2.0).

O ar-mac reescreve as chamadas em Swift e não copia o código desses projetos.

---

## English summary

ar-mac is a native macOS menu-bar app (Swift Package, macOS 14+, Apple Silicon) that controls an LG ThinQ air conditioner through the official ThinQ Connect API. It has a menu-bar popover for daily control and a full window for energy cost (in R$), one-shot timers, presets and settings.

- Create a personal access token at https://connect-pat.lgthinq.com. Paste it only into the app. The app stores it in the macOS Keychain.
- Install with `scripts/instalar.sh`. Try the demo with `open --env ARMAC_DEMO=1 build/ar-mac.app`. Read the state from the terminal with `swift run armac-cli estado`.
- Limits: the API accepts one setting per command, so presets beep a few times. There is no sleep timer through the API. While the unit is off, only power and timers work. Timers are one-shot. Repeating schedules, kW Manager, Maintenance, Sleep+, fixed vane, beep and hourly energy stay in the ThinQ phone app.
- Run the tests with `scripts/test.sh`.
- Credits: gabrielcs-aero/lg-ac-desktop (MIT) and LG's thinqconnect (Apache-2.0) as API references.

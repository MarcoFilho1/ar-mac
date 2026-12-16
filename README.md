<div align="center">

# ❄︎ ar-mac

**Controle o ar-condicionado LG e a TV LG pela barra de menus do Mac.**

App nativo para macOS, feito em SwiftUI. Sem Python, sem servidor, sem app do celular aberto.

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-M1%2B-555)
![LG ThinQ](https://img.shields.io/badge/LG-ThinQ%20Connect-A50034)
![Licença MIT](https://img.shields.io/badge/licen%C3%A7a-MIT-blue)

[English summary](#english-summary)

<img src="docs/imagens/energia.png" alt="Janela do ar-mac na seção Energia, com o gasto de hoje, o total do mês, a projeção e um gráfico por dia" width="760">

</div>

> As imagens deste README usam o modo demonstração. Os números são inventados.

---

## Sumário

- [O que o app faz](#o-que-o-app-faz)
- [Telas](#telas)
- [Requisitos](#requisitos)
- [Instalação](#instalação)
- [Primeiro uso](#primeiro-uso)
- [Atalhos](#atalhos)
- [Como funciona](#como-funciona)
- [Privacidade e segurança](#privacidade-e-segurança)
- [Limites](#limites)
- [Modo demonstração](#modo-demonstração)
- [Linha de comando](#linha-de-comando)
- [Desenvolvimento](#desenvolvimento)
- [Créditos](#créditos)
- [Licença](#licença)

---

## O que o app faz

### ❄︎ Ar-condicionado

| Recurso | Detalhe |
|---|---|
| **Ícone na barra de menus** | Um floco: aceso com o ar ligado, apagado com o ar desligado. |
| **Controle rápido no menu** | Ligar e desligar, temperatura (16° a 30°, de 0,5° em 0,5°), modo, ventilação (Nível 1 a 5 e Automática), movimento do vento e luz do visor. |
| **Energia em reais** | Gasto de hoje, total do mês, projeção do mês e comparação entre dias e meses, com a tarifa da sua conta de luz. |
| **Timers** | Ligar às… e desligar às… O próprio ar guarda os horários, então eles funcionam com o Mac desligado. |
| **Desligar daqui a X min** | O app converte "daqui a 1 h 30" em "desligar às 23:40", porque o ar só aceita horários. |
| **Presets** | Sono, Frio máximo, Eco e Resfriamento rápido. Você edita os presets e cria presets novos. |
| **De qualquer lugar** | O app fala com a nuvem da LG. Você controla o ar de qualquer lugar com internet. |

### 📺 TV LG (webOS)

| Recurso | Detalhe |
|---|---|
| **Aba TV no menu** | Ligar e desligar, volume, app, entrada HDMI e controle remoto com setas. |
| **Tela da TV no Mac** | Uma miniatura no menu e uma imagem grande na janela. Você vê o que está na TV e navega à distância. |
| **Teclado** | Na janela, as setas, o Enter, o Esc, o H, o espaço e o + e o − controlam a TV. |
| **Pareamento simples** | O app procura a TV na rede. Você aceita o aviso na TV uma vez. |

---

## Telas

<table>
  <tr>
    <td width="36%" valign="top">
      <img src="docs/imagens/menu-tv.png" alt="Menu da barra com a aba TV aberta: volume, miniatura da tela da TV, app, entrada e controle remoto">
      <p align="center"><sub><b>Menu da barra</b>, com as abas <i>Ar do quarto</i> e <i>TV</i></sub></p>
    </td>
    <td valign="top">
      <img src="docs/imagens/timers.png" alt="Seção Timers: horário único para ligar e desligar e botões de desligar daqui a X minutos">
      <p align="center"><sub><b>Timers</b>: horário único e "desligar daqui a…"</sub></p>
      <img src="docs/imagens/presets.png" alt="Seção Presets: Sono, Frio máximo, Eco e Resfriamento rápido">
      <p align="center"><sub><b>Presets</b>: um clique muda todo o ar</sub></p>
    </td>
  </tr>
</table>

<div align="center">
  <img src="docs/imagens/tv.png" alt="Seção TV da janela: a tela da TV grande e o controle remoto ao lado" width="820">
  <p><sub><b>TV</b>: a tela da TV no Mac, com o controle ao lado</sub></p>
</div>

---

## Requisitos

- Mac com Apple Silicon (M1 ou mais novo) e macOS 14 ou mais novo.
- Xcode ou as Command Line Tools, com Swift 6. Para instalar as ferramentas, execute `xcode-select --install`.
- Ar-condicionado LG já conectado ao app **LG ThinQ** do celular.
- Um token pessoal da LG (PAT, Personal Access Token). Veja [Primeiro uso](#primeiro-uso).
- Opcional: uma TV LG com webOS na mesma rede do Mac.

> Testado com o LG Dual Inverter `S3NQ12JA31L` (12.000 BTU/h). Outros modelos LG com ThinQ devem funcionar, mas os recursos podem mudar.

---

## Instalação

O app não tem versão pronta para baixar. Você compila o app no seu Mac:

1. Clone o repositório:

   ```sh
   git clone https://github.com/MarcoFilho1/ar-mac.git
   cd ar-mac
   ```

2. Execute o script de instalação:

   ```sh
   scripts/instalar.sh
   ```

O script compila o app, copia o app para `/Applications/ar-mac.app` e abre o app. O floco aparece na barra de menus.

| Variável | Efeito |
|---|---|
| `ARMAC_SEM_BUILD=1` | Usa o `build/ar-mac.app` que já existe, sem compilar. |
| `ARMAC_SEM_ABRIR=1` | Instala sem abrir o app no fim. |

---

## Primeiro uso

### 1. Conecte o ar-condicionado

> **ATENÇÃO:** o token dá controle total dos seus aparelhos LG. Cole o token só no ar-mac. Não cole o token em chat, e-mail, issue ou arquivo.

1. Abra https://connect-pat.lgthinq.com e entre com a mesma conta do app LG ThinQ.
2. Crie um token com permissão de leitura e controle dos aparelhos.
3. Copie o token.
4. Abra o ar-mac e cole o token na tela de boas-vindas.
5. Clique em **Conectar**. O app testa o token antes de guardar o token.

O app guarda o token no Keychain do macOS. Se o Mac pedir permissão para o ar-mac ler o Keychain, clique em **Permitir sempre**.

### 2. Informe a tarifa de energia

1. Abra a janela (⌘O) e vá em **Ajustes**.
2. Digite o valor do kWh da sua conta de luz, por exemplo `0,95`.

Sem a tarifa, o app mostra o consumo só em kWh.

### 3. Pareie a TV (opcional)

A TV não usa token. O Mac conversa direto com a TV pela rede de casa.

1. Ligue a TV na mesma rede do Mac.
2. Abra **Ajustes** no ar-mac e vá à seção **TV**.
3. Clique em **Procurar na rede**. Se a TV não aparecer, digite o IP da TV.
4. Clique em **Parear…**.
5. Aceite o aviso na TV com o controle remoto. Você tem cerca de 60 segundos.

Para ligar a TV desligada pelo Mac, ative **Ligar via Wi-Fi** (ou **Ligar pelo celular**) nas configurações da TV.

---

## Atalhos

| Atalho | Ação |
|---|---|
| ⌥⌘A | Abre o menu do floco, de qualquer app. |

Com o menu do floco aberto:

| Atalho | Ação |
|---|---|
| ⌘O | Abre a janela. |
| ⌘, | Abre os Ajustes. |
| ⌘T | Abre a seção TV da janela (na aba TV). |
| ⌘Q | Fecha o app. |

Na seção **TV** da janela:

| Tecla | Ação na TV |
|---|---|
| Setas | Navegar |
| Enter | OK |
| Esc | Voltar |
| H | Início |
| Espaço | Play e pausa |
| + e − | Volume |

---

## Como funciona

```mermaid
flowchart LR
    subgraph Mac
        A[ar-mac]
        K[(Keychain)]
    end
    A -- token --- K
    A -- HTTPS --> L[Nuvem LG ThinQ Connect]
    L --> AC[Ar-condicionado]
    A -- "rede local (wss, porta 3001)" --> TV[TV LG webOS]
```

- **Ar-condicionado:** o app usa a API oficial **ThinQ Connect** da LG. O app lê o estado do ar a cada 30 segundos com o menu fechado e a cada 5 segundos com o menu aberto. A energia vem da própria medição do ar, por dia e por mês.
- **TV:** o app usa o protocolo de controle das TVs LG webOS, na rede local. A tela da TV chega como imagens capturadas pela própria TV.
- **Comandos:** o app envia um comando por vez e tenta de novo quando o ar está ocupado. Cinco cliques seguidos no − viram um comando só.

---

## Privacidade e segurança

- O token da LG e a chave de pareamento da TV ficam só no **Keychain** do macOS. O app não grava essas chaves em arquivo nem em log.
- O app fala só com a LG (para o ar) e com a sua TV (na rede local). Não existe servidor do ar-mac, nem coleta de dados.
- O app aceita o certificado da TV só no endereço da TV que você configurou.
- As imagens da tela da TV ficam só na memória. O app não grava essas imagens em disco.
- A captura da tela da TV só roda com a aba TV do menu aberta ou com a seção TV da janela visível.

---

## Limites

**Limites do ar-condicionado** (vêm do modelo e da API da LG):

- A API aceita um ajuste por comando. Um preset envia vários comandos, e o ar apita algumas vezes.
- A API não tem o timer de sono. O preset Sono usa "desligar daqui a 8 h".
- Com o ar desligado, o ar aceita só ligar e timers.
- Os timers valem uma vez.
- O Resfriamento rápido precisa do app aberto, porque o Mac acompanha a temperatura do quarto.

Estes recursos ficam só no app LG ThinQ do celular:

- programação que se repete (por exemplo, todo dia às 22h);
- kW Manager, Manutenção e Dormir+;
- posição fixa da aleta e bipe;
- consumo de energia por hora.

**Limites da TV:**

- A TV só responde na mesma rede do Mac. Fora de casa, a aba TV mostra "TV fora de alcance".
- A tela da TV chega como imagens, sem som: cerca de 2 por segundo na janela e 1 por segundo no menu. Ela serve para navegar, não para assistir.
- Alguns apps bloqueiam a captura. Nesse caso, o app mostra "Tela indisponível".

---

## Modo demonstração

O modo demonstração usa um ar e uma TV simulados. Ele não fala com a LG nem com a rede.

```sh
scripts/build-app.sh
open --env ARMAC_DEMO=1 build/ar-mac.app
```

---

## Linha de comando

A ferramenta `armac-cli` lê o estado do ar no Terminal. Ela lê o token do item `lg-thinq-pat` do Keychain.

1. Se o item não existir, crie o item. O `security` pede o token duas vezes e não mostra o que você digita:

   ```sh
   security add-generic-password -s lg-thinq-pat -a "$USER" -w
   ```

2. Leia o estado do ar:

   ```sh
   swift run armac-cli estado
   ```

---

## Desenvolvimento

| Pasta | Conteúdo |
|---|---|
| `Sources/ArMacCore` | Núcleo sem interface: API da LG, modelo do ar, energia, timers, presets, TV e Keychain. |
| `Sources/ArMac` | App: menu da barra (AppKit) e janela (SwiftUI). |
| `Sources/ArMacCLI` | Ferramenta `armac-cli`. |
| `Tests/ArMacCoreTests` | Testes automáticos, com respostas da LG gravadas e sem dados pessoais. |
| `docs/` | Design, planos e as confirmações feitas no ar real. |

Execute os testes:

```sh
scripts/test.sh
```

---

## Créditos

Estes projetos serviram de referência para a API da LG:

- [gabrielcs-aero/lg-ac-desktop](https://github.com/gabrielcs-aero/lg-ac-desktop) (licença MIT).
- [thinqconnect](https://github.com/thinq-connect/pythinqconnect), biblioteca oficial da LG (licença Apache-2.0).
- [aiowebostv](https://github.com/home-assistant-libs/aiowebostv), biblioteca do Home Assistant para TVs LG webOS (licença Apache-2.0).

O ar-mac reescreve as chamadas em Swift e não copia o código desses projetos.

ar-mac não tem ligação com a LG Electronics. LG, ThinQ e webOS são marcas da LG Electronics.

---

## Licença

O ar-mac usa a licença [MIT](LICENSE). Você pode usar, copiar e modificar o código, desde que mantenha o aviso de copyright.

---

## English summary

**ar-mac** is a native macOS menu-bar app (SwiftUI, macOS 14+, Apple Silicon) that controls an **LG ThinQ air conditioner** and an **LG webOS TV**.

- **Air conditioner** (official LG ThinQ Connect API, works from anywhere): a snowflake icon that lights up when the unit is on; quick controls in the menu (power, temperature, mode, fan, swing, display light); energy cost in R$ (today, month, projection, day and month comparison); one-shot on/off timers stored on the unit; "turn off in X min"; editable presets.
- **TV** (local network only): a TV tab in the menu (power, volume, app, HDMI input, remote) and a live view of the TV screen, about 2 frames per second and no sound, with keyboard control.
- **Install:** `git clone`, then `scripts/instalar.sh`. There is no prebuilt download.
- **Setup:** create a personal access token at https://connect-pat.lgthinq.com and paste it only into the app. Pair the TV in Settings → TV and accept the prompt on the TV.
- **Privacy:** the token and the TV key stay in the macOS Keychain. The app talks only to LG and to your TV. No server, no analytics.
- **Demo:** `open --env ARMAC_DEMO=1 build/ar-mac.app`. **Tests:** `scripts/test.sh`.
- License: MIT. Not affiliated with LG Electronics.

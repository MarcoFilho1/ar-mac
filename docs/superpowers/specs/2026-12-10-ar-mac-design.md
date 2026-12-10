# ar-mac: controle do ar-condicionado LG pelo Mac — design

Data: 2026-12-10 · Nome do projeto provisório: `ar-mac`

## 1. Intenção

O Marco comprou um split LG Dual Inverter 12.000 BTU/h (evaporadora `S3NQ12JA31L`, modelo ThinQ `RAC_0B0001_WW`, apelido "Ar do quarto") e já o conectou ao app LG ThinQ do celular. Ele quer controlar o ar pelo MacBook, sem pegar o celular, com cara de app nativo e premium do macOS, e ver quanto o ar gasta de energia em reais.

O projeto open-source `gabrielcs-aero/lg-ac-desktop` (MIT, Python + Qt, só Linux) é a **base de referência**: mostra quais chamadas da API oficial fazer, os presets, o resfriamento rápido e os cuidados com erros da LG. Não copiamos o código; reescrevemos em Swift. O README dá crédito ao autor.

## 2. Objetivos

1. **Ícone na barra de menus** com o controle do dia a dia (layout "opção 2", ver §6.1).
2. **Janela completa** (⌘O) com barra lateral para o que leva mais tempo: Energia, Timers, Presets, Ajustes (ver §6.2).
3. **Energia em reais**: gasto de hoje, total do mês, projeção do mês e comparação entre dias e entre meses.
4. **"Desligar daqui a X min"**, que o modelo não tem: o app converte em "desligar às HH:MM" (timer por horário, que o próprio ar guarda).
5. Aparência e comportamento de app nativo: SwiftUI, materiais translúcidos, SF Symbols, modo escuro e claro, atalhos de teclado.

## 3. Não objetivos

- Programação que repete (ex.: todo dia às 22h), Smart Routines, Pre-Cool: ficam no app ThinQ do celular. **Decisão do Marco.** A API também não oferece.
- Recursos que só o app ThinQ tem (a API não expõe): posição fixa da aleta, Dormir+, kW Manager, secagem automática, desumidificação programada, som (bipe), consumo por hora, tempo de funcionamento.
- Vários aparelhos ou várias casas. O app trata um ar-condicionado (o primeiro `DEVICE_AIR_CONDITIONER` da conta). Se a conta tiver mais de um, a escolha fica em Ajustes; a interface não precisa de lista.
- Linux, Windows, iPhone. Só macOS.
- Publicar na App Store.

## 4. Anti-objetivos (falha mesmo que "funcione")

- Parecer app web ou app Qt dentro do Mac: controles fora do padrão, janelas sem material, fontes erradas.
- Guardar o token em arquivo de texto ou em `UserDefaults`, ou mostrar o token em log.
- Mudar o estado do ar sem o usuário pedir (por exemplo, ao abrir o app ou ao ler o estado).
- Mostrar um valor de energia ou de reais que não bate com o app ThinQ.
- Prometer na interface um recurso que o modelo não aceita (ex.: modo Automático, Aquecer).

## 5. Restrições e fatos verificados

### 5.1 API oficial LG ThinQ Connect

- Autenticação por **Personal Access Token (PAT)** criado em `https://connect-pat.lgthinq.com`. O Marco já criou o token e ele está no Keychain: serviço `lg-thinq-pat`, conta `$USER`.
- Referência de implementação: biblioteca oficial Python `thinqconnect` 1.0.15 (Apache-2.0), arquivos `thinq_api.py`, `const.py`, `country.py`, `devices/air_conditioner.py`, `mqtt_client.py`. O builder lê ali a URL base por região, os cabeçalhos obrigatórios (`Authorization: Bearer`, `x-country`, `x-message-id`, `x-client-id`, `x-api-key`, `x-service-phase`) e a chave pública de API. País: `BR`.
- `x-client-id`: UUID aleatório gerado uma vez e guardado (a LG pede um id estável por cliente).
- Chamadas usadas: lista de aparelhos, perfil, estado, controle (`POST devices/{id}/control`), perfil de energia e consumo de energia (`devices/energy/{id}/usage?property=energyUsage&period=DAILY|MONTHLY&startDate&endDate`).
- Erros 2208/2209 (aparelho ocupado ou lento): reenviar com espera de 1,5 s e 3 s, como o projeto base faz. Comandos saem um por vez, em ordem. O aparelho apita uma vez por comando, então mudanças feitas juntas devem ir num único payload.

### 5.2 Perfil real do aparelho (lido em 2026-12-10)

| Recurso | Leitura/escrita | Valores |
|---|---|---|
| `operation.airConOperationMode` | r/w | `POWER_ON`, `POWER_OFF` |
| `airConJobMode.currentJobMode` | r/w | `COOL`, `AIR_DRY`, `FAN` (sem AUTO, sem HEAT) |
| `temperature.targetTemperature` | r/w | 16–30 °C, passo 0,5 |
| `temperature.currentTemperature` | r | temperatura do quarto |
| `airFlow.windStrength` | r/w | `LOW`, `MID`, `HIGH`, `AUTO` |
| `airFlow.windStrengthDetail` | r/w | `NATURE`, `LOW`, `LOW_MID`, `MID`, `MID_HIGH`, `HIGH` |
| `airFlow.windStep` | r/w | 1–5 (o ThinQ mostra "Nível 1–5") |
| `windDirection.rotateUpDown` | r/w | `true`/`false` ("Circular de cima para baixo") |
| `display.light` | r/w | `ON`, `OFF` |
| `timer` | r/w | só **absoluto**: `absoluteHourToStart/MinuteToStart`, `absoluteHourToStop/MinuteToStop`; `absoluteStart/StopTimer` = `UNSET` para cancelar |
| `sleepTimer` | r/w | `relativeHourToStop/MinuteToStop`; `relativeStopTimer` = `UNSET` |
| `runState.currentState` | r | `NORMAL`, `ERROR` |
| energia | r | propriedade `energyUsage`, valores em **Wh** |

Fatos confirmados contra o app ThinQ: o timer absoluto vale **uma vez** ("Horário único"); `energyUsage` está em Wh (API 956 = ThinQ 0,96 kWh no mesmo dia; mês 1.762 = 1,76 kWh). O ar foi conectado em 2026-12-09: antes disso, os valores são zero.

### 5.3 Outras restrições

- macOS no Mac do Marco (Apple Silicon). Versão mínima do macOS: decisão do builder (ver §9).
- Uso pessoal. Distribuição: o `.app` é compilado e instalado em `/Applications` no Mac do Marco, como os outros apps dele (PoupAI, Falaí).
- Projetos do Marco seguem git flow: branch de feature → PR → revisão → merge feito por ele. Sem reescrever histórico. Sem linha "Generated with Claude Code" nos PRs nem `Co-Authored-By` nos commits.
- **Repositório: privado agora, público depois** (decisão do Marco). Como o histórico não será reescrito, nada da conta real entra em commit desde o primeiro dia: respostas gravadas da LG passam por limpeza (id do aparelho, número de série, ids de cliente e de mensagem, apelidos da casa trocados por valores falsos) antes de virar fixture. O token nunca vai para arquivo.
- **Testes no ar real: permitidos** (decisão do Marco). O builder pode enviar comandos ao aparelho para confirmar o que só o aparelho responde (§8). Cada comando apita e muda o quarto: agrupar esses testes em sessões curtas, avisar o Marco antes de cada sessão e devolver o ar ao estado em que estava.

## 6. O que o Marco decidiu

### 6.1 Barra de menus (opção 2, protótipo aprovado)

Protótipo: `.superpowers/brainstorm/62834-1796914024/content/barra-de-menus-completa.html` (opção 2).

- Ícone `❄︎` (SF Symbol equivalente) na barra; ao lado, a temperatura alvo ("23°") quando ligado. Desligado: só o ícone. Mostrar a temperatura é um ajuste.
- Painel (popover/`MenuBarExtra` em estilo janela), de cima para baixo:
  1. Nome do aparelho + chave liga/desliga.
  2. "Quarto em 30°" + temperatura alvo com − e + (passo 0,5°).
  3. Dois blocos: **Modo** e **Ventilação**; cada um abre submenu.
  4. Linhas de menu: Movimento do vento ›, Timer ›, Presets ›, Energia hoje (kWh · R$) ›, Luz do visor (chave).
  5. Abrir janela… ⌘O · Ajustes… ⌘, · Sair ⌘Q.
  6. Linha de estado: conexão + "atualizado agora" + timer ativo ("desliga às 23:40").
- Submenus:
  - **Modo**: Frio, Desumidificação, Ventilação.
  - **Ventilação**: Nível 1–5, Automática, Natural (ver §8, mapeamento).
  - **Movimento do vento**: Circular ligado / desligado.
  - **Timer**: desligar daqui a 30 min, 1 h, 1 h 30, 2 h, 3 h (cada item mostra o horário calculado); Desligar às…; Ligar às…; Cancelar timer. Nota: "O próprio ar guarda o horário. Funciona com o Mac desligado."
  - **Presets**: lista dos presets (§6.3).
  - **Energia**: hoje, ontem, mês (kWh · R$), mini gráfico por mês, "Ver detalhes na janela…".
- Com o ar desligado, os controles ficam esmaecidos; liga/desliga, timers, presets e energia continuam usáveis.

### 6.2 Janela completa (protótipo aprovado)

Protótipo: `.superpowers/brainstorm/73620-1796918373/content/janela.html`.

Janela com barra lateral (estilo Ajustes do Sistema). No topo da barra lateral: cartão do aparelho (nome, estado, modo, alvo, quarto). No rodapé: estado da conexão.

1. **Energia** (seção inicial): três cartões — Hoje (R$ grande, kWh embaixo), Mês atual (R$, kWh, "desde DD/MM" quando o mês começou sem dados), Projeção do mês (média diária dos dias com dados × dias do mês). Gráfico "Comparação" com abas **Dias** e **Meses**; barras com o valor em R$ em cima; dias/meses sem dados aparecem como traço e uma nota explica o motivo.
2. **Timers**: Horário único (Ligar às / Desligar às, com seletor de hora e chave); "Desligar daqui a…" (30 min–3 h, mostra o horário que será marcado); Timer de sono (horas + chave). Aviso: programação que repete fica no app ThinQ.
3. **Presets**: lista com ícone, nome, ajustes em etiquetas, botão Editar; botão "+ Novo preset". Os presets aparecem no menu da barra.
4. **Ajustes**: Conta LG (token no Keychain, botão Trocar…; aparelho e modelo); Conta de luz (tarifa R$/kWh com impostos, com dica "valor total ÷ kWh consumidos"); App (abrir com o Mac, temperatura ao lado do ícone, atalho global para abrir o menu).

Mudar a tarifa recalcula todos os valores em reais na hora.

### 6.3 Presets padrão

| Preset | Ajustes |
|---|---|
| Sono | Frio, 25°, ventilação nível 1, visor apagado, timer de sono 8 h |
| Frio máximo | Frio, 16°, ventilação nível 5, circular ligado |
| Eco | Frio, 26°, ventilação automática |
| Resfriamento rápido | força máxima (16°, nível 5) até o quarto chegar no alvo (padrão 23°); depois alvo = 23° e ventilação volta à anterior. Precisa do app aberto (o Mac acompanha). Desiste após 3 h. Lógica de referência: `lg_ac/boost.py`. |

O usuário edita e cria presets na janela. Um preset aplica tudo num único comando (um bipe).

## 7. Abordagens consideradas

| | Abordagem | Troca | Escolha |
|---|---|---|---|
| **A** | App nativo SwiftUI; camada LG reescrita em Swift (HTTP com `URLSession`) | Melhor acabamento e um único `.app` sem Python; mais trabalho inicial, MQTT em Swift é a parte difícil | **Escolhida pelo Marco** |
| B | Interface SwiftUI + código Python do projeto base por trás | Reaproveita tudo, inclusive MQTT; mas embute Python no app, duas linguagens, app maior | Descartada |
| C | Manter PySide6/Qt e só restilizar | Mais rápido; nunca parece app do Mac — contra o objetivo "premium nativo" | Descartada |

## 8. Chamadas do design (minhas, não confirmadas pelo Marco)

- **Atualização do estado**: consulta (`GET` estado) a cada 30 s com o menu fechado e a cada 5 s com o menu ou a janela abertos, e logo após cada comando. MQTT (atualização ao vivo, como `lg_ac/live.py`) fica para depois da primeira versão.
- **Energia**: buscar `DAILY` dos últimos 31 dias e `MONTHLY` dos últimos 12 meses; atualizar a cada 15 min e ao abrir a seção. A LG não aceita data futura em `endDate`.
- **Ventilação**: o app mostra Nível 1–5 (`windStep`), Automática (`windStrength=AUTO`) e Natural (`windStrengthDetail=NATURE`). O builder confirma no aparelho real como os três campos interagem (o estado lido em 2026-12-10 foi `windStrength=AUTO` + `windStrengthDetail=NATURE` enquanto o ThinQ mostrava "Nível 5").
- **"Desligar daqui a X min"**: calcula a hora local de agora + X e envia timer absoluto de desligar. Se já houver "ligar às", o app avisa antes de trocar.
- **Tarifa**: **R$ 0,95/kWh** já preenchida (decisão do Marco, 2026-12-10); editável em Ajustes. Se o usuário apagar o valor, o app mostra só kWh e um convite para preencher.
- **Primeira abertura**: se o Keychain já tem `lg-thinq-pat`, o app copia o token uma vez para um item próprio no Keychain e passa a ler só esse item (evita pedido de acesso a cada nova versão assinada ad-hoc). Sem token, tela simples pedindo o token (campo seguro) com link para o site da LG.
- **Primeira etapa do plano: gravar respostas reais** (só leitura): lista de aparelhos, perfil, estado, perfil de energia, consumo DAILY e MONTHLY. Limpas como em §5.3, viram fixtures dos testes da camada LG e do modo demonstração. As respostas de erro 2208/2209 vêm da documentação e do projeto base, se não aparecerem nos testes reais.
- **Confirmações no ar real** (sessão curta, logo após as fixtures): mapeamento da ventilação (`windStep` × `windStrength` × `windStrengthDetail`); se um preset inteiro cabe num payload; convivência do timer absoluto com o timer de sono; se o limite do dia em DAILY bate com o ThinQ.

## 9. Fica a critério do builder

- Estrutura do projeto Xcode / Swift Package, versão mínima do macOS, uso de `MenuBarExtra` vs `NSStatusItem` + `NSPopover`, desde que o visual siga os protótipos.
- Persistência de presets e ajustes (fora do Keychain, que guarda só o token).
- Testes: a camada LG precisa de testes com respostas gravadas (sem chamar a LG); um modo demonstração com ar simulado ajuda no desenvolvimento da interface.
- Ícone do app e nome final (o Marco decide o nome depois; `ar-mac` é provisório).
- Assinatura: assinatura local (ad-hoc) basta para uso pessoal.

## 10. Créditos

- `gabrielcs-aero/lg-ac-desktop` (MIT): referência de comportamento, presets e resfriamento rápido.
- `thinqconnect` (LG Electronics, Apache-2.0): referência da API.

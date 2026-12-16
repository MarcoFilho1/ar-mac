# Confirmações no ar real

Sessão de 10/12/2026, com o ar-condicionado real (modelo `RAC_0B0001_WW`). O estado inicial era desligado, modo frio, alvo 26 °C, ventilação nível 5, luz ligada, sem timers. O estado final ficou igual.

Cada item mostra o payload enviado e o resultado lido 3 s depois.

## 1. Ventilação

| Payload | Resultado |
|---|---|
| `{"airFlow":{"windStep":3}}` | windStep 3, windStrength MID, windStrengthDetail MID |
| `{"airFlow":{"windStrength":"AUTO"}}` | AUTO + NATURE, sem windStep |
| `{"airFlow":{"windStrengthDetail":"NATURE"}}` | igual ao AUTO |
| `{"airFlow":{"windStrength":"LOW"}}` | windStep 1, LOW, LOW |
| `{"airFlow":{"windStrengthDetail":"MID_HIGH"}}` | windStep 4, HIGH, MID_HIGH |

Conclusão: os níveis 1 a 5 são LOW, LOW_MID, MID, MID_HIGH e HIGH. "Natural" e "Automática" são o mesmo estado (AUTO + NATURE, sem windStep). O app mostra "Nível 1" a "Nível 5" e "Automática".

## 2. Vários recursos num comando

- Com `operation POWER_ON` junto e o ar já ligado: erro `2302 Command not supported in POWER_ON`.
- Cinco recursos juntos (modo, temperatura, airFlow, display, sleepTimer): a API aceita sem erro, mas nada muda.
- `temperature` e `airFlow` juntos: só a temperatura muda.
- Cada recurso sozinho funciona.

Conclusão: envie um recurso por comando. Várias chaves do mesmo recurso funcionam juntas (por exemplo, hora e minuto do timer). Um preset vira vários bipes.

## 3. Temperatura

| Payload | Resultado |
|---|---|
| `{"temperature":{"coolTargetTemperature":25,"unit":"C"}}` | uma vez erro `2201`, outra vez funcionou |
| `{"temperature":{"targetTemperature":25,"unit":"C"}}` | funcionou |
| `{"temperature":{"coolTargetTemperature":25.5}}` | funcionou |
| `{"temperature":{"targetTemperature":24}}` | funcionou |

Conclusão: use `{"temperature":{"targetTemperature":t}}`, sem `unit` (somente leitura no perfil), em qualquer modo.

## 4. Timers

- Sono `{"sleepTimer":{"relativeHourToStop":8,"relativeMinuteToStop":0}}`: aceito, mas `relativeStopTimer` continua `UNSET`. O mesmo vale para 2 h e 1 h 0 min. Com 1 h 30 min, erro `2201`.
- `{"timer":{"absoluteHourToStop":15,"absoluteMinuteToStop":0}}`: `absoluteStopTimer` fica `SET` em 15:00.
- `{"timer":{"absoluteStopTimer":"UNSET"}}`: cancela.
- Com o ar desligado, `{"timer":{"absoluteHourToStart":16,"absoluteMinuteToStart":0}}` deixa `absoluteStartTimer` em `SET`, e `{"timer":{"absoluteStartTimer":"UNSET"}}` cancela.

Conclusão: o timer de sono não funciona pela API neste modelo. Use o timer por horário ("desligar daqui a 8 h").

## 5. Ar desligado

`{"temperature":{"targetTemperature":25}}` com o ar desligado: erro `2304 Command not supported in POWER OFF`.

Conclusão: desligado, o aparelho aceita só `operation` e `timer`. Ligar o ar já ligado (ou desligar o desligado) dá `2302`, e o app trata isso como sucesso.

## 6. Energia

A API informou 806 Wh em 09/12 e 1063 Wh em 10/12. O app ThinQ mostrou 0,96 kWh mais cedo no mesmo dia, antes de mais uso. Unidade confirmada: Wh.

# 09 — Impedimentos e bloqueios

> Registro das incompatibilidades que impedem a execução segura do laboratório.
> Um impedimento **não** é convertido em aprovação: o backend afetado recebe o
> status `BLOCKED` e o motivo é documentado aqui.

## 1. Estado atual

**Nenhum impedimento bloqueante registrado.**

| Verificação | Resultado | Evidência |
|---|---|---|
| PoC Netkit-JH × Docker (POC-01…07) | **7/7 PASS** | `evidence/poc-20261211T010817Z/` |
| Execução de referência (`20261211T0130Z`) | **19/19 PASS** | `evidence/20261211T0130Z/` |
| Integridade das evidências (EXP-07) | **PASS** | `integrity-check.txt` |
| Restrições de isolamento mantidas | **sim** | `cap_drop=ALL`, `no-new-privileges`, seccomp ativo, sem portas publicadas |

As restrições de compatibilidade que exigiram ajustes — mas **não** impedem a
execução — estão listadas em `docs/08-poc-docker.md`, seção
“Desvios de compatibilidade adotados”.

## 2. Critério de bloqueio

O laboratório considera a execução **BLOCKED** quando, em qualquer um dos casos
abaixo, a alternativa segura não existe:

1. Netkit-JH 1.1.3 não inicializa a topologia dentro do contêiner com
   `cap_drop: ALL`, seccomp padrão e sem `--privileged`.
2. A única forma de operar exige publicar portas, montar o socket Docker,
   conceder capabilities ou desabilitar seccomp/AppArmor.
3. O backend declarado (Netkit-JH) precisa ser substituído silenciosamente por
   outro (por exemplo, Kathará) para que os cenários passem.
4. As evidências não podem ser coletadas de forma íntegra e reproduzível.

Nesses casos, o status publicado é `BLOCKED` — nunca `PASS` — e o backend
alternativo só é usado se estiver explicitamente declarado.

## 3. Modelo de registro

```text
ID:            IMP-<ano>-<sequencial>
Data (UTC):    AAAA-MM-DDTHH:MM:SSZ
Backend:       netkit | kathara
Etapa:         install | boot | exec | collect | verify
Sintoma:       descrição objetiva, sem interpretação
Diagnóstico:   causa técnica confirmada
Tentativas:    o que foi testado e por que não resolveu
Decisão:       BLOCKED | mitigado (com desvio documentado)
Impacto:       cenários afetados e o que permanece válido
Evidência:     evidence/<RUN_ID>/...
```

## 4. Histórico

| ID | Data | Situação | Decisão |
|---|---|---|---|
| — | 2026-12-11 | Nenhuma incompatibilidade impeditiva nas etapas do PoC e da matriz | — |

# REVISÃO ARQUITETURAL — EXECUÇÃO CONTAINERIZADA

## Objetivo

Priorizar a execução do laboratório em Docker, eliminando, sempre que tecnicamente viável, a necessidade de provisionamento manual de uma máquina virtual dedicada.

## Requisitos arquiteturais

1. Implementar uma arquitetura com backends intercambiáveis.
2. Utilizar Netkit-JH como backend primário, preservando o atendimento ao enunciado acadêmico.
3. Disponibilizar Kathará como backend alternativo, sem substituir silenciosamente o Netkit.
4. Compartilhar a topologia, os cenários experimentais e os critérios de avaliação entre os backends.
5. Criar adaptadores específicos para inicialização, encerramento, acesso aos consoles e coleta de evidências.

## Containerização

- Criar Dockerfile e Docker Compose.
- Fixar as versões das imagens e dependências.
- Utilizar volumes persistentes exclusivamente para os arquivos necessários ao projeto e suas evidências.
- Não publicar portas experimentais no hospedeiro.
- Isolar as redes experimentais.
- Separar a etapa de instalação da etapa de execução.
- Garantir a limpeza dos recursos experimentais após o encerramento.

## Validação do Netkit-JH

Antes de implementar os demais componentes:

- Investigar a compatibilidade do User-mode Linux com Docker.
- Verificar os requisitos do kernel hospedeiro.
- Identificar restrições relacionadas a seccomp, namespaces e capacidades Linux.
- Realizar um teste mínimo de inicialização de uma máquina Netkit.
- Verificar comunicação entre duas máquinas Netkit.
- Validar acesso ao console por tmux.
- Documentar incompatibilidades encontradas.

Não utilizar contêineres privilegiados ou desabilitar mecanismos de segurança automaticamente para contornar incompatibilidades.

Caso a execução segura não seja possível, interromper esse backend e documentar o impedimento.

## Backend alternativo Kathará

- Utilizar a integração nativa com Docker.
- Reaproveitar os arquivos lab.conf e .startup quando compatíveis.
- Validar as diferenças de inicialização, interfaces e roteamento.
- Executar os mesmos testes defensivos.
- Registrar as diferenças metodológicas.

## Gravação e evidências

Manter Asciinema e tmux como ferramentas de gravação interativa.

Adicionar ao manifesto experimental:

- Backend utilizado.
- Versão do Docker.
- Identificador e digest das imagens.
- Versão do kernel hospedeiro.
- Versão do kernel experimental.
- Configuração de isolamento.
- Tempo de inicialização.
- Consumo de memória.
- Resultados observados.

## Critérios adicionais de aceite

- Ambiente reproduzível a partir de um clone do repositório.
- Ausência de alterações nas regras de firewall do hospedeiro.
- Ausência de conectividade externa durante os experimentos.
- Evidências persistentes após a remoção dos contêineres.
- Gravações interativas reproduzíveis.
- Documentação das diferenças entre os backends.

Inicie pela prova de conceito de compatibilidade do Netkit-JH com Docker, antes de implementar a infraestrutura completa.
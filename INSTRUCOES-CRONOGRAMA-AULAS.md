# Cronograma de Aulas — configuração e uso

A interface está em `cronograma-aulas.html`; o esquema do banco está em `supabase-cronograma-aulas.sql`.

## Situação atual

- O projeto Supabase escolhido é `meu-financeiro-extras`, já utilizado pelo sistema financeiro. As tabelas do cronograma usam o prefixo `cronograma_` para separação lógica.
- O esquema SQL foi executado no painel do Supabase; a tabela `cronograma_membros` foi conferida e contém o administrador `joseluizpurific@gmail.com` com `papel = admin` e `ativo = true`.
- A página HTML já contém a URL e a chave pública do projeto `meu-financeiro-extras`.
- A publicação mais recente do GitHub Pages foi confirmada como concluída com sucesso. Ainda é necessário testar o login e as operações na interface.

## Acesso de administrador

1. A conta `joseluizpurific@gmail.com` já existe em Supabase Authentication > Users.
2. A tabela `cronograma_membros` já autoriza esse endereço como administrador.
3. Acesse a página Cronograma de Aulas publicada e entre usando a senha dessa conta no projeto Supabase `meu-financeiro-extras`.

## Cadastro da equipe

Para cada integrante:
1. Crie a conta de autenticação em Supabase > Authentication > Users (ou use uma conta já existente no mesmo projeto).
2. Na plataforma, abra **Equipe e acessos** e cadastre o mesmo e-mail com o perfil apropriado.
3. O integrante acessa a plataforma com esse e-mail e sua senha.

A plataforma não cria usuários de autenticação diretamente, pois isso exigiria uma função segura no servidor. Não compartilhe senhas entre integrantes.

## Perfis

- **Administrador:** gerencia membros, profissionais, municípios, metas e conteúdos; também pode agendar e registrar aulas.
- **Equipe:** consulta cadastros, agenda aulas, registra execução e atualiza observações. Não pode gerenciar cadastros-base nem excluir aulas.

## Regras

- Metas são totais por profissional e município para todo o projeto.
- A plataforma contabiliza aulas agendadas e ministradas; aulas canceladas não consomem a meta.
- A aplicação verifica conflitos de horário e o banco impede sobreposição para o mesmo profissional, inclusive entre municípios.
- O cronograma usa tabelas e políticas próprias. Mesmo assim, como o projeto Supabase é compartilhado com o financeiro, mantenha políticas RLS ativas e nunca coloque uma chave `service_role` ou `secret` no HTML.

## Testes antes de uso real

1. Entrar como administrador.
2. Cadastrar dois municípios, um profissional, uma meta e conteúdos.
3. Agendar uma aula.
4. Tentar agendar o mesmo profissional em horário sobreposto em outro município; o banco deve rejeitar.
5. Marcar execução e conferir a meta.
6. Entrar com conta de equipe e verificar que não consegue alterar cadastros-base.
7. Entrar no segundo dispositivo e confirmar que os dados aparecem.


## Atualização v2 (02/12/2026)

Execute também `supabase-cronograma-aulas-v2.sql` (já aplicado no projeto atual). Ele:
- confere a meta no banco (também ao trocar profissional/município de uma aula);
- permite aulas e reuniões que terminam no dia seguinte (término antes do início);
- libera a edição de aulas para administrador, quem criou ou o próprio profissional (e-mail do cadastro); reuniões para administrador ou quem criou;
- impede ficar sem administrador ativo;
- mostra para a Equipe apenas o próprio cadastro de acesso;
- ativa a atualização em tempo real entre aparelhos.

## Atualização v3 (02/12/2026)

`supabase-cronograma-aulas-v3.sql` (já aplicado): locais por município, meta total do município, matérias de cada instrutor, valor da aula, controle de pagamento (pago/em aberto, só administrador altera) e valor padrão por aula (`cronograma_config`).
Agendamento numa janela única com cadastro rápido (＋) de município, instrutor, meta do instrutor, local, matéria e conteúdo. Aba Pagamentos com resumo mensal por instrutor.

## Atualização v5 (03/12/2026)

`supabase-cronograma-aulas-v5.sql` (já aplicado) e função `supabase/functions/cronograma-convidar` (já publicada):
- papel **instrutor**: vê só as próprias aulas, registra "Aula ministrada" com participantes e fotos (bucket privado `cronograma-fotos`); não cria/edita agenda nem vê valores de outros;
- botão **🔑 Dar acesso** no cadastro do instrutor envia convite por e-mail (precisa do e-mail no cadastro);
- agendamento semanal ("Repetir toda semana até…"), painel **Avisos para enviar** (aulas dos próximos 2–3 dias), registro de aviso enviado;
- **📄 Relatório** por município (imprimir/PDF e planilha CSV) e **📲 Enviar resumo do mês** em Pagamentos;
- o banco impede marcar aula como ministrada antes do horário de início.

## Atualização v6 (11/12/2026)

`supabase-cronograma-aulas-v6.sql` (já aplicado): histórico da reunião.
- "Marcar como realizada" agora abre uma janela para registrar o que aconteceu, quem esteve presente e fotos (pasta `reunioes/<id>` do bucket `cronograma-fotos`);
- reuniões já realizadas têm o botão **📝 Registrar/Editar histórico**; dá para acrescentar ou remover fotos depois;
- o histórico aparece no cartão da reunião, com data e hora do registro.

## Atualização v7 (11/12/2026)

`supabase-cronograma-aulas-v7.sql` (já aplicado):
- **Instrutor:** além das próprias aulas, vê "Minha agenda" (calendário só dele), "Minhas matérias e conteúdos" e "Meus pagamentos" aula a aula (a receber / recebido).
- **Alunos:** em Municípios, botão **🎓 Link dos alunos** gera um link por município (`?turma=<código>`), sem senha, com a agenda do município, instrutor de cada aula, local e todas as matérias e conteúdos. Não mostra valores, telefones nem e-mails. **↻ Trocar link** invalida o anterior.
- Histórico da reunião aceita qualquer arquivo (PDF, Word, planilha…), até 20 MB.

## Atualização v8 (11/12/2026)

`supabase-cronograma-aulas-v8.sql` (já aplicado): perfis na tela passam a ser só **Administrador e Instrutor**. Alunos não têm login: acessam pelo **🎓 Link dos alunos** do município. ("equipe" e "aluno" continuam aceitos no banco só por compatibilidade, sem opção na tela.)

## Atualização v9 (11/12/2026)

`supabase-cronograma-aulas-v9.sql` (já aplicado): **Municípios onde atua** no cadastro do instrutor ("🌐 Todos os municípios" ou uma lista). Ao agendar aula, depois de escolher o município, o campo Instrutor mostra só quem atende aquele município. Cadastros antigos ficaram como "todos".

## Atualização v10 (11/12/2026)

`supabase-cronograma-aulas-v10.sql` (já aplicado): **Manuais do curso** (aba Matérias e conteúdos).
- O administrador envia Word (.docx) ou PDF. Word: tópicos pelos estilos Título 1/Título 2 (conteúdo de cada tópico guardado no banco). PDF: tópicos pelos marcadores; sem marcadores, uma página por tópico.
- Alunos (link do município) e instrutores veem o ícone 📗, abrem o sumário e leem tópico por tópico (Anterior/Próximo, setas do teclado, Esc volta ao sumário).
- O arquivo original fica no bucket público `cronograma-manuais` (necessário para o PDF abrir para alunos sem login).

## Atualização v11 (11/12/2026)

`supabase-cronograma-aulas-v11.sql` (já aplicado): na Visão geral, o cartão do instrutor em "Saldo de aulas por município" é clicável e abre o lançamento de **várias matérias** e dos **conteúdos** de cada uma (com "marcar todos" e selos ✔ ministrado / agendado). O cartão mostra o andamento por matéria. Ao agendar aula, a matéria e os conteúdos ainda pendentes já vêm marcados.

## Atualização v12 (11/12/2026)

`supabase-cronograma-aulas-v12.sql` (já aplicado): campo **⚠️ Ocorrências** no registro "Aula ministrada" (instrutor e administrador). Aparece destacado no cartão da aula e num painel "Ocorrências registradas pelos instrutores" (últimos 30 dias) na Visão geral do administrador.

## Atualização v13 (11/12/2026)

`supabase-cronograma-aulas-v13.sql` (já aplicado): quando a aula é marcada como ministrada (pelo instrutor ou pelo administrador) e está sem valor, o banco usa o valor padrão da aula; ela entra em Pagamentos como "em aberto / a receber".

## Atualização v14 (11/12/2026)

`supabase-cronograma-aulas-v14.sql` (já aplicado): o instrutor só registra a aula. Pode marcar "ministrada" (a partir do início), escrever como foi, ocorrências, participantes, situação dos conteúdos previstos e acrescentar fotos. O banco ignora qualquer tentativa de mudar data, horário, local, município, matéria, título, valor, pagamento, voltar para agendada, cancelar, trocar conteúdos ou apagar fotos. Cadastros, agenda, reuniões, metas e manuais continuam só com o administrador.

## Atualização v15 (11/12/2026)

Instrutor pode **↩ Desfazer** uma aula marcada como ministrada por engano (se ainda não foi paga) e **✎ Conteúdos**: incluir, trocar ou retirar conteúdos das aulas dele (antes ou no registro). O título do conteúdo vem sempre do cadastro. Continua sem poder mexer em data, horário, local, município, valor, pagamento, cancelar ou apagar fotos.


## Atualização v17 (16/12/2026)

`supabase-cronograma-aulas-v17.sql` (já aplicado): cada reunião tem **Quem pode ver** — 🔒 Só a coordenação ou 🎓 Coordenação e alunos (escolha obrigatória ao cadastrar). O aluno passa a ver, no link do município, as aulas do município e as reuniões/eventos liberados (título, data, horário, local/link). O que é só da coordenação é filtrado no banco e não chega à página do aluno. No cartão da reunião há um botão para mostrar/esconder do aluno.

## Atualização v18 (16/12/2026)

`supabase-cronograma-aulas-v18.sql` (já aplicado): aba **📦 Estoque** (só administrador) para camisetas, ecobags, manuais, jalecos e outros materiais.
- Cada item tem nome, tamanho/modelo, quantidade, **valor por unidade**, aviso de quantidade mínima e observações; a tela soma o valor por item e o valor total em estoque.
- A quantidade só muda por movimento: **＋ Entrada** (compra), **－ Saída** (entrega, com município opcional) ou **Contagem** (corrige para o número contado). O banco impede saída maior que o estoque e guarda data, quem registrou e saldo.
- Entrada com valor diferente: o item passa a valer o custo médio.
- Item com histórico deve ser desativado; excluir apaga também as entradas e saídas dele.

## Previsão semanal clicável (17/12/2026)

Na Visão geral, cada dia de **Próximos 7 dias** abre uma janela com as aulas e reuniões daquele dia (com os mesmos botões da Agenda) e os botões **＋ Agendar aula** e **＋ Agendar reunião**, já com a data preenchida. Não muda nada no banco.

Na Agenda há um só par de botões, no topo: **＋ Agendar aula** e **＋ Agendar reunião**. Eles usam o dia selecionado no calendário (mostrado ao lado do título); sem dia selecionado, a data inicial é hoje.

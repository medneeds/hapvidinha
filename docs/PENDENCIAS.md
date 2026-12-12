# Pendências de infraestrutura — HapMap (Hospital Guarás)

Atualizado em 11/12/2026.

## Como o HapMap está publicado
- Endereço oficial: **www.passomed.com.br/hapmap**. A Vercel (projeto `passomed`, `vercel.json`) repassa `/hapmap/*` para a VPS.
- VPS Hostinger `srv2235132` (179.198.101.103), com Dokploy:
  - app `hapmap-frontend` → este repositório, branch `main`, build estático servido por nginx (`dist/`, app em `dist/hapmap/`);
  - compose `hapmap-supabase-macgut` → Supabase próprio em `supabase.hapmap.com.br` (banco real do Guarás).
- `hapmap.com.br` redireciona no navegador para `www.passomed.com.br/hapmap/auth` (`src/lib/canonicalRedirect.ts`).
  O redirecionamento não pode ir para o servidor: a Vercel busca o app justamente em `hapmap.com.br/hapmap`.

## Pendências
1. **Guardar a `ANTHROPIC_API_KEY` no Dokploy.** Hoje a chave da admissão inteligente está só nos arquivos da VPS
   (`/etc/dokploy/compose/hapmap-supabase-macgut/code/.env` e a linha `ANTHROPIC_API_KEY: ${ANTHROPIC_API_KEY}`
   no serviço `functions` do `docker-compose.yml`). Um "Deploy" do compose pelo Dokploy pode regravar esses arquivos
   e apagar a chave. Fazer: cadastrar a variável na aba Environment e a mesma linha no compose, pelo painel, sem redeploy.
2. **Senha do Dokploy.** O acesso de `medicals.tech@gmail.com` foi redefinido em 11/12/2026 e a senha não ficou guardada.
   Para gerar outra: `docker exec -it $(docker ps -q -f name=^dokploy\\.) pnpm run reset-password` no terminal da VPS.
3. **Deploy automático.** O app `hapmap-frontend` usa um link Git genérico e não recebe aviso de push: cada publicação hoje
   é disparada à mão (webhook de deploy do Dokploy pelo terminal). Avaliar cadastrar o webhook no GitHub deste repositório.
4. **Chave da Anthropic do PassoMed expira em 06/01/2027** (`passomed-admissao-key`). Renovar antes, senão a admissão
   inteligente para no PassoMed.
5. **Código do HapMap em dois lugares.** Este repositório (produção do Guarás) e `passomed/instances/hapmap`
   (antiga instância hapmap.passomed.com.br). Definir uma fonte única para não divergirem.
6. **Dependência da VPS.** Se a VPS cair, `passomed.com.br/hapmap` cai junto (o resto do PassoMed segue no ar).
   Backup de antes da sincronização: `/root/backups/hapmap-2026-12-11-antes-sync.dump` — falta backup automático periódico.

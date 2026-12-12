# Operação do HapMap e do PassoMed — manual vivo

Leia antes de mexer em produção. Atualize a seção **Lições** sempre que um erro, travamento ou retrabalho
acontecer, com a causa e a regra que evita a repetição. Pendências abertas ficam em `docs/PENDENCIAS.md`.

## Mapa
| Peça | Onde | Como publica |
|---|---|---|
| HapMap (Hospital Guarás) | repo `medneeds/hapvidinha`, branch `main` | VPS Hostinger `srv2235132`, Dokploy app `hapmap-frontend` (nginx estático). **Deploy automático**: `/etc/cron.d/hapmap-autodeploy` roda `/usr/local/bin/hapmap-autodeploy` a cada minuto (log em `/var/log/hapmap-autodeploy.log`) |
| Banco do HapMap | Supabase próprio na VPS (`supabase.hapmap.com.br`, compose `hapmap-supabase-macgut`, container `hapmap-supabase-macgut-db-1`) | migração pelo terminal da VPS (ver Banco) |
| PassoMed (demais instituições) | repo `medneeds/passomed`, branch `whitelabel` | Vercel projeto `passomed` (automático no push) |
| Banco do PassoMed | Supabase em nuvem `jbyincgtjnmzrzuloyks` (org PassoMed) | SQL Editor do painel |
| Endereço oficial do HapMap | `www.passomed.com.br/hapmap` | `vercel.json` do PassoMed repassa `/hapmap`, `/hapmap/` e `/hapmap/:path+` para `hapmap.com.br/hapmap/...` |

`hapmap.com.br` redireciona no navegador (`src/lib/canonicalRedirect.ts`) para a tela de login oficial.

## Rotina de mudança (HapMap)
1. Alterar em `hapvidinha`, rodar `npx tsc --noEmit -p tsconfig.app.json`, `npm run build` e os testes da área (`npx vitest run src/...`).
2. Mudança visual: tirar print local (playwright + Chrome) em desktop e 390 px antes de publicar.
3. Banco: script em `supabase/migrations/`, testado num Postgres local de ensaio (incluindo reaplicar), backup antes (`pg_dump -Fc` em `/root/backups`), aplicado em transação, conferido por checksum do arquivo baixado.
4. `git push origin main` → o cron publica em até ~1 min; conferir `tail /var/log/hapmap-autodeploy.log` e o site no ar (com `?nc=` para fugir do cache).

## Lições (causa → regra)
- **Script embutido bloqueado (12/12/2026).** Janelas de impressão (blob/`about:blank`) herdam a CSP do passomed.com.br (`script-src 'self'`); script inline e `onclick` param de funcionar sem erro visível. → Nunca usar script inline nem `on*=` em HTML gerado; comportamento vai em arquivo de `public/` (ex.: `public/print-window.js`) com URL absoluta. Testar fluxos de janela com a CSP real do PassoMed.
- **Caminho /hapmap (11/12/2026).** Arquivos de `public/` com caminho fixo quebram sob `/hapmap`. → Sempre `publicUrl()` (`src/lib/basePath.ts`); rotas via `ROUTER_BASENAME`.
- **Repasse da Vercel.** `:path*` não pegou `/hapmap/` com barra final. → Manter as três regras explícitas no `vercel.json`.
- **Dependência fora do repositório.** `clinical_notes` e `is_fixed_bed` existiam só no banco do PassoMed. → Antes de levar código entre ambientes, listar tabelas, RPCs e colunas usadas (`.from`, `.rpc`) e conferir no banco de destino.
- **Trava de pré-requisitos salvou produção.** O script SQL parou sozinho quando faltavam funções de acesso. → Todo script de banco começa com bloco de checagem que aborta a transação.
- **Cache do navegador.** Após deploy, alguns viram a versão antiga. → Avisar Ctrl+Shift+R; conferir com `?nc=`.
- **Terminal web da Hostinger.** A sessão expira e às vezes o primeiro texto digitado se perde. → Focar o `.xterm-helper-textarea` antes de digitar; preferir o deploy automático; tarefas longas em comando único.
- **Segredos.** Senhas e chaves nunca passam pelo chat: campo oculto (`read -s`) no terminal, cartão de login do navegador, ou o próprio usuário digita.
- **Antes de dizer "pronto".** Conferir no ar o que foi publicado (arquivo novo servido, bundle com a mudança) e avisar o que ainda depende do usuário.

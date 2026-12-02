require('dotenv').config();
const path = require('path');
const express = require('express');
const mysql = require('mysql2/promise');
const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const cors = require('cors');
const helmet = require('helmet');
const rateLimit = require('express-rate-limit');

const { PORT = 3000, DB_HOST = 'localhost', DB_PORT = 3306, DB_USER = 'root',
        DB_PASSWORD = '', DB_NAME = 'biblioteca', JWT_SECRET, CORS_ORIGIN } = process.env;

if (!JWT_SECRET || JWT_SECRET === 'troque-isto') {
  console.error('❌ Defina um JWT_SECRET de verdade no arquivo .env');
  process.exit(1);
}

const pool = mysql.createPool({
  host: DB_HOST, port: DB_PORT, user: DB_USER, password: DB_PASSWORD,
  database: DB_NAME, waitForConnections: true, connectionLimit: 10,
});

const app = express();
app.use(helmet({ contentSecurityPolicy: false })); // CSP desligada: o front usa Tailwind/FontAwesome via CDN
if (CORS_ORIGIN) app.use(cors({ origin: CORS_ORIGIN }));
app.use(express.json({ limit: '10kb' }));
app.use(express.static(path.join(__dirname, 'public')));

/* ---------- helpers ---------- */
const emailOk = e => /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(e) && e.length <= 160;
const sign = id => jwt.sign({ id }, JWT_SECRET, { expiresIn: '7d' });
const DUMMY_HASH = bcrypt.hashSync('dummy-password', 10); // evita revelar se o e-mail existe pelo tempo de resposta

function auth(req, res, next) {
  const h = req.headers.authorization || '';
  try {
    req.uid = jwt.verify(h.startsWith('Bearer ') ? h.slice(7) : '', JWT_SECRET).id;
    next();
  } catch {
    res.status(401).json({ erro: 'Sessão expirada. Entre novamente.' });
  }
}
const livroId = req => {
  const id = Number(req.params.id ?? req.body?.livroId);
  if (!Number.isInteger(id) || id < 1) { const e = new Error('Livro inválido'); e.status = 400; throw e; }
  return id;
};
const getUsuario = async id => (await pool.query('SELECT * FROM vw_perfil_stats WHERE usuario_id = ?', [id]))[0][0];

/* ---------- autenticação ---------- */
const limiter = rateLimit({ windowMs: 15 * 60 * 1000, limit: 30, standardHeaders: true, legacyHeaders: false,
  message: { erro: 'Muitas tentativas. Tente de novo em alguns minutos.' } });

app.post('/api/auth/cadastro', limiter, async (req, res) => {
  const nome = String(req.body.nome || '').trim();
  const email = String(req.body.email || '').trim().toLowerCase();
  const senha = String(req.body.senha || '');
  if (nome.length < 2 || nome.length > 120) return res.status(400).json({ erro: 'Informe seu nome completo.' });
  if (!emailOk(email)) return res.status(400).json({ erro: 'E-mail inválido.' });
  if (senha.length < 8 || senha.length > 72) return res.status(400).json({ erro: 'A senha precisa ter de 8 a 72 caracteres.' });
  try {
    const hash = await bcrypt.hash(senha, 10);
    const [r] = await pool.query('INSERT INTO usuarios (nome, email, senha_hash) VALUES (?, ?, ?)', [nome, email, hash]);
    res.status(201).json({ token: sign(r.insertId) });
  } catch (e) {
    if (e.code === 'ER_DUP_ENTRY') return res.status(409).json({ erro: 'Este e-mail já está cadastrado.' });
    throw e;
  }
});

app.post('/api/auth/login', limiter, async (req, res) => {
  const email = String(req.body.email || '').trim().toLowerCase();
  const senha = String(req.body.senha || '');
  const [[u]] = await pool.query('SELECT id, senha_hash FROM usuarios WHERE email = ?', [email]);
  const ok = await bcrypt.compare(senha, u ? u.senha_hash : DUMMY_HASH);
  if (!u || !ok) return res.status(401).json({ erro: 'E-mail ou senha incorretos.' });
  res.json({ token: sign(u.id) });
});

/* ---------- perfil ---------- */
app.get('/api/me', auth, async (req, res) => {
  const u = await getUsuario(req.uid);
  if (!u) return res.status(401).json({ erro: 'Usuário não encontrado.' });
  res.json(u);
});

app.put('/api/me', auth, async (req, res) => {
  const nome = String(req.body.nome || '').trim();
  if (nome.length < 2 || nome.length > 120) return res.status(400).json({ erro: 'Nome inválido.' });
  await pool.query('UPDATE usuarios SET nome = ? WHERE id = ?', [nome, req.uid]);
  res.json(await getUsuario(req.uid));
});

/* ---------- livros (público para leitura logada) ---------- */
app.get('/api/generos', auth, async (_req, res) => {
  res.json((await pool.query('SELECT id, nome FROM generos ORDER BY id'))[0]);
});

app.get('/api/livros', auth, async (req, res) => {
  const busca = String(req.query.busca || '').trim();
  const genero = String(req.query.genero || '').trim();
  const where = [], args = [];
  if (busca) { where.push('(titulo LIKE ? OR autor LIKE ?)'); args.push(`%${busca}%`, `%${busca}%`); }
  if (genero) { where.push('genero = ?'); args.push(genero); }
  const sql = `SELECT * FROM vw_catalogo ${where.length ? 'WHERE ' + where.join(' AND ') : ''} ORDER BY id`;
  res.json((await pool.query(sql, args))[0]);
});

app.get('/api/livros/:id', auth, async (req, res) => {
  const [[l]] = await pool.query('SELECT * FROM vw_catalogo WHERE id = ?', [livroId(req)]);
  l ? res.json(l) : res.status(404).json({ erro: 'Livro não encontrado.' });
});

/* ---------- favoritos ---------- */
app.get('/api/favoritos', auth, async (req, res) => {
  const [rows] = await pool.query('SELECT livro_id FROM favoritos WHERE usuario_id = ? ORDER BY criado_em DESC', [req.uid]);
  res.json(rows.map(r => r.livro_id));
});

app.post('/api/favoritos/:id/alternar', auth, async (req, res) => {
  const id = livroId(req);
  await pool.query('CALL sp_alternar_favorito(?, ?)', [req.uid, id]);
  const [[f]] = await pool.query('SELECT COUNT(*) AS n FROM favoritos WHERE usuario_id = ? AND livro_id = ?', [req.uid, id]);
  res.json({ favorito: f.n > 0 });
});

/* ---------- empréstimos ---------- */
app.get('/api/emprestimos', auth, async (req, res) => {
  const [rows] = await pool.query('SELECT * FROM vw_emprestimos_ativos WHERE usuario_id = ? ORDER BY data_prevista', [req.uid]);
  res.json(rows);
});

app.post('/api/emprestimos', auth, async (req, res) => {
  await pool.query('CALL sp_alugar_livro(?, ?)', [req.uid, livroId(req)]); // regras (limite, estoque) ficam no banco
  res.status(201).json({ ok: true });
});

app.post('/api/emprestimos/:id/devolver', auth, async (req, res) => {
  await pool.query('CALL sp_devolver_livro(?, ?)', [req.uid, livroId(req)]);
  res.json({ ok: true });
});

/* ---------- erros ---------- */
app.use('/api', (_req, res) => res.status(404).json({ erro: 'Rota não encontrada.' }));

app.use((err, _req, res, _next) => {
  if (err.status) return res.status(err.status).json({ erro: err.message });
  if (err.sqlState === '45000') return res.status(400).json({ erro: err.sqlMessage }); // mensagens das procedures
  if (err.code === 'ER_NO_REFERENCED_ROW_2') return res.status(404).json({ erro: 'Livro não encontrado.' });
  if (err.type === 'entity.parse.failed') return res.status(400).json({ erro: 'JSON inválido.' });
  console.error(err);
  res.status(500).json({ erro: 'Erro interno no servidor.' });
});

pool.query('SELECT 1').then(() => {
  app.listen(PORT, () => console.log(`📚 Biblioteca rodando em http://localhost:${PORT}`));
}).catch(e => {
  console.error('❌ Não consegui conectar no MySQL:', e.message, '\n   Confira DB_USER / DB_PASSWORD no .env e se o biblioteca.sql foi executado.');
  process.exit(1);
});
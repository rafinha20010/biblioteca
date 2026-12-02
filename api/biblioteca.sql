-- =====================================================================
--  Alvaro's Library - Banco de dados (MySQL 8+)
--  Como usar no MySQL Workbench:
--    File > Open SQL Script > escolha este arquivo > clique no raio (Execute)
-- =====================================================================

DROP DATABASE IF EXISTS biblioteca;
CREATE DATABASE biblioteca
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_unicode_ci;
USE biblioteca;

-- ---------------------------------------------------------------------
--  TABELAS
-- ---------------------------------------------------------------------

-- Usuários (tela de cadastro / login)
-- IMPORTANTE: nunca salve a senha pura. O backend deve gerar o hash
-- (ex.: bcrypt) e gravar em senha_hash.
CREATE TABLE usuarios (
  id            INT UNSIGNED  NOT NULL AUTO_INCREMENT,
  nome          VARCHAR(120)  NOT NULL,
  email         VARCHAR(160)  NOT NULL,
  senha_hash    VARCHAR(255)  NOT NULL,
  criado_em     DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  atualizado_em DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_usuarios_email (email)
) ENGINE=InnoDB;

-- Gêneros / categorias (filtro da home)
CREATE TABLE generos (
  id   TINYINT UNSIGNED NOT NULL AUTO_INCREMENT,
  nome VARCHAR(40)      NOT NULL,
  PRIMARY KEY (id),
  UNIQUE KEY uq_generos_nome (nome)
) ENGINE=InnoDB;

-- Livros (cor_inicio / cor_fim = gradiente da capa usado no site)
CREATE TABLE livros (
  id               INT UNSIGNED     NOT NULL AUTO_INCREMENT,
  titulo           VARCHAR(160)     NOT NULL,
  autor            VARCHAR(120)     NOT NULL,
  genero_id        TINYINT UNSIGNED NOT NULL,
  sinopse          TEXT             NOT NULL,
  exemplares_total TINYINT UNSIGNED NOT NULL DEFAULT 1,
  cor_inicio       CHAR(7)          NOT NULL DEFAULT '#8b5cf6',
  cor_fim          CHAR(7)          NOT NULL DEFAULT '#f472b6',
  criado_em        DATETIME         NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_livros_genero (genero_id),
  KEY idx_livros_busca (titulo, autor),
  CONSTRAINT fk_livros_genero FOREIGN KEY (genero_id) REFERENCES generos (id),
  CONSTRAINT ck_livros_exemplares CHECK (exemplares_total >= 0)
) ENGINE=InnoDB;

-- Favoritos (relação muitos-para-muitos usuário <-> livro)
CREATE TABLE favoritos (
  usuario_id INT UNSIGNED NOT NULL,
  livro_id   INT UNSIGNED NOT NULL,
  criado_em  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (usuario_id, livro_id),
  CONSTRAINT fk_fav_usuario FOREIGN KEY (usuario_id) REFERENCES usuarios (id) ON DELETE CASCADE,
  CONSTRAINT fk_fav_livro   FOREIGN KEY (livro_id)   REFERENCES livros   (id) ON DELETE CASCADE
) ENGINE=InnoDB;

-- Empréstimos (data_devolucao NULL = ainda alugado)
CREATE TABLE emprestimos (
  id              INT UNSIGNED NOT NULL AUTO_INCREMENT,
  usuario_id      INT UNSIGNED NOT NULL,
  livro_id        INT UNSIGNED NOT NULL,
  data_emprestimo DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  data_prevista   DATETIME     NOT NULL,
  data_devolucao  DATETIME     NULL,
  PRIMARY KEY (id),
  KEY idx_emp_usuario (usuario_id, data_devolucao),
  KEY idx_emp_livro   (livro_id, data_devolucao),
  CONSTRAINT fk_emp_usuario FOREIGN KEY (usuario_id) REFERENCES usuarios (id) ON DELETE CASCADE,
  CONSTRAINT fk_emp_livro   FOREIGN KEY (livro_id)   REFERENCES livros   (id)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
--  DADOS INICIAIS (os mesmos 12 livros do site)
-- ---------------------------------------------------------------------

INSERT INTO generos (id, nome) VALUES
  (1, 'Romance'),
  (2, 'Fantasia'),
  (3, 'Terror'),
  (4, 'Clássico'),
  (5, 'Mistério');

INSERT INTO livros (id, titulo, autor, genero_id, sinopse, exemplares_total, cor_inicio, cor_fim) VALUES
  (1,  'Dom Casmurro', 'Machado de Assis', 1,
       'Bentinho narra a dúvida que marcou a literatura brasileira: Capitu o traiu ou não?',
       3, '#6366f1', '#8b5cf6'),
  (2,  'O Cortiço', 'Aluísio Azevedo', 1,
       'A vida num cortiço do Rio de Janeiro do século XIX, entre ambição, miséria e desejo.',
       2, '#f97316', '#f43f5e'),
  (3,  'Memórias Póstumas de Brás Cubas', 'Machado de Assis', 1,
       'Um defunto autor conta sua vida com ironia e humor ácido.',
       2, '#0ea5e9', '#6366f1'),
  (4,  'Iracema', 'José de Alencar', 1,
       'A lenda de amor entre a indígena Iracema e o colonizador português Martim.',
       3, '#10b981', '#14b8a6'),
  (5,  'Alice no País das Maravilhas', 'Lewis Carroll', 2,
       'Ao seguir um coelho branco, Alice cai num mundo onde nada faz sentido.',
       4, '#ec4899', '#a855f7'),
  (6,  'Frankenstein', 'Mary Shelley', 3,
       'Um cientista cria vida e precisa lidar com as consequências de sua ambição.',
       2, '#475569', '#1e293b'),
  (7,  'Drácula', 'Bram Stoker', 3,
       'O conde da Transilvânia chega à Inglaterra e um grupo de amigos tenta detê-lo.',
       1, '#b91c1c', '#450a0a'),
  (8,  'Orgulho e Preconceito', 'Jane Austen', 1,
       'Elizabeth Bennet e o Sr. Darcy precisam superar orgulho e primeiras impressões.',
       3, '#f472b6', '#fb923c'),
  (9,  'A Metamorfose', 'Franz Kafka', 4,
       'Gregor Samsa acorda transformado em um inseto gigante.',
       2, '#84cc16', '#15803d'),
  (10, 'Sherlock Holmes: Um Estudo em Vermelho', 'Arthur Conan Doyle', 5,
       'A primeira aventura do detetive mais famoso do mundo e de seu amigo Watson.',
       3, '#d97706', '#78350f'),
  (11, 'O Alienista', 'Machado de Assis', 4,
       'Dr. Bacamarte decide internar metade da cidade de Itaguaí num manicômio.',
       2, '#06b6d4', '#3b82f6'),
  (12, 'Os Miseráveis', 'Victor Hugo', 4,
       'A trajetória de Jean Valjean na França do século XIX.',
       1, '#7c3aed', '#312e81');

-- ---------------------------------------------------------------------
--  VIEWS
-- ---------------------------------------------------------------------

-- Catálogo da home: livro + gênero + exemplares disponíveis
CREATE VIEW vw_catalogo AS
SELECT
  l.id, l.titulo, l.autor, g.nome AS genero, l.sinopse,
  l.cor_inicio, l.cor_fim, l.exemplares_total,
  l.exemplares_total - COUNT(e.id) AS exemplares_disponiveis
FROM livros l
JOIN generos g ON g.id = l.genero_id
LEFT JOIN emprestimos e ON e.livro_id = l.id AND e.data_devolucao IS NULL
GROUP BY l.id, g.nome;

-- Aba "Meus livros": empréstimos em aberto, com dias restantes
-- (dias_restantes negativo = atrasado)
CREATE VIEW vw_emprestimos_ativos AS
SELECT
  e.id AS emprestimo_id, e.usuario_id, l.id AS livro_id, l.titulo, l.autor,
  l.cor_inicio, l.cor_fim, e.data_emprestimo, e.data_prevista,
  DATEDIFF(e.data_prevista, NOW()) AS dias_restantes
FROM emprestimos e
JOIN livros l ON l.id = e.livro_id
WHERE e.data_devolucao IS NULL;

-- Aba "Perfil": estatísticas do usuário
CREATE VIEW vw_perfil_stats AS
SELECT
  u.id AS usuario_id, u.nome, u.email, u.criado_em,
  (SELECT COUNT(*) FROM emprestimos e WHERE e.usuario_id = u.id AND e.data_devolucao IS NULL)     AS alugados_agora,
  (SELECT COUNT(*) FROM emprestimos e WHERE e.usuario_id = u.id AND e.data_devolucao IS NOT NULL) AS devolvidos,
  (SELECT COUNT(*) FROM favoritos f   WHERE f.usuario_id = u.id)                                  AS favoritos
FROM usuarios u;

-- ---------------------------------------------------------------------
--  PROCEDURES (regras do aluguel: limite de 3 livros, 14 dias, estoque)
-- ---------------------------------------------------------------------

DELIMITER $$

CREATE PROCEDURE sp_alugar_livro(IN p_usuario INT UNSIGNED, IN p_livro INT UNSIGNED)
BEGIN
  DECLARE v_total INT;
  DECLARE v_em_uso INT;
  DECLARE v_ativos INT;
  DECLARE v_repetido INT;

  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    RESIGNAL;
  END;

  START TRANSACTION;

  -- trava a linha do livro para evitar dois aluguéis simultâneos do último exemplar
  SELECT exemplares_total INTO v_total FROM livros WHERE id = p_livro FOR UPDATE;
  IF v_total IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Livro não encontrado';
  END IF;

  SELECT COUNT(*) INTO v_ativos FROM emprestimos
   WHERE usuario_id = p_usuario AND data_devolucao IS NULL;
  IF v_ativos >= 3 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Limite de 3 livros alugados atingido';
  END IF;

  SELECT COUNT(*) INTO v_repetido FROM emprestimos
   WHERE usuario_id = p_usuario AND livro_id = p_livro AND data_devolucao IS NULL;
  IF v_repetido > 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Você já está com este livro';
  END IF;

  SELECT COUNT(*) INTO v_em_uso FROM emprestimos
   WHERE livro_id = p_livro AND data_devolucao IS NULL;
  IF v_em_uso >= v_total THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Livro indisponível';
  END IF;

  INSERT INTO emprestimos (usuario_id, livro_id, data_prevista)
  VALUES (p_usuario, p_livro, DATE_ADD(NOW(), INTERVAL 14 DAY));

  COMMIT;
END$$

CREATE PROCEDURE sp_devolver_livro(IN p_usuario INT UNSIGNED, IN p_livro INT UNSIGNED)
BEGIN
  UPDATE emprestimos
     SET data_devolucao = NOW()
   WHERE usuario_id = p_usuario AND livro_id = p_livro AND data_devolucao IS NULL;

  IF ROW_COUNT() = 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Nenhum empréstimo em aberto para este livro';
  END IF;
END$$

-- Liga/desliga favorito com uma única chamada (o coração do site)
CREATE PROCEDURE sp_alternar_favorito(IN p_usuario INT UNSIGNED, IN p_livro INT UNSIGNED)
BEGIN
  IF EXISTS (SELECT 1 FROM favoritos WHERE usuario_id = p_usuario AND livro_id = p_livro) THEN
    DELETE FROM favoritos WHERE usuario_id = p_usuario AND livro_id = p_livro;
  ELSE
    INSERT INTO favoritos (usuario_id, livro_id) VALUES (p_usuario, p_livro);
  END IF;
END$$

DELIMITER ;

-- ---------------------------------------------------------------------
--  TESTES RÁPIDOS (descomente para experimentar)
-- ---------------------------------------------------------------------
-- Usuário de teste (senha_hash fictício; o backend real deve gerar o hash):
-- INSERT INTO usuarios (nome, email, senha_hash) VALUES ('Teste', 'teste@email.com', 'hash_de_exemplo');
-- CALL sp_alugar_livro(1, 1);
-- CALL sp_alternar_favorito(1, 5);
-- SELECT * FROM vw_catalogo;
-- SELECT * FROM vw_emprestimos_ativos WHERE usuario_id = 1;
-- SELECT * FROM vw_perfil_stats WHERE usuario_id = 1;
-- CALL sp_devolver_livro(1, 1);
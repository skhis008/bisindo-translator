CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "vector";

CREATE TABLE IF NOT EXISTS users (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    full_name VARCHAR(120) NOT NULL,
    email VARCHAR(150) UNIQUE NOT NULL,
    password_hash TEXT NOT NULL,
    role VARCHAR(30) NOT NULL CHECK (role IN ('deaf_user', 'public_staff', 'admin')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS bisindo_gloss_dictionary (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    gloss_token VARCHAR(50) UNIQUE NOT NULL,
    category VARCHAR(50) NOT NULL,
    animation_asset_key VARCHAR(120) NOT NULL,
    description TEXT,
    embedding vector(768),           
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS translation_logs (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID REFERENCES users(id) ON DELETE SET NULL,
    direction VARCHAR(20) NOT NULL CHECK (direction IN ('gloss_to_text', 'text_to_gloss')),
    input_payload JSONB NOT NULL,
    output_payload JSONB NOT NULL,
    facial_expression VARCHAR(30),
    latency_ms INTEGER,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_users_email ON users(email);
CREATE INDEX idx_gloss_token ON bisindo_gloss_dictionary(gloss_token);
CREATE INDEX idx_translation_logs_user_id ON translation_logs(user_id);

INSERT INTO bisindo_gloss_dictionary (gloss_token, category, animation_asset_key, description)
VALUES
    ('HALO', 'sapaan', 'anim_halo', 'Lambaian tangan terbuka menyapa'),
    ('TERIMA_KASIH', 'sapaan', 'anim_terima_kasih', 'Tangan menyentuh dagu lalu bergerak ke depan'),
    ('SAYA', 'pronomina', 'anim_saya', 'Telunjuk menunjuk ke arah dada sendiri'),
    ('MAU', 'kata_kerja', 'anim_mau', 'Gerakan tangan menarik ke arah diri sendiri'),
    ('DAFTAR', 'kampus', 'anim_daftar', 'Gerakan menulis di telapak tangan'),
    ('KULIAH', 'kampus', 'anim_kuliah', 'Isyarat belajar/kampus'),
    ('DIMANA', 'tanya', 'anim_dimana', 'Kedua telapak tangan terbuka menghadap atas disertai ekspresi bertanya')
ON CONFLICT (gloss_token) DO NOTHING;

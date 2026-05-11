#!/bin/bash
set -e

# Flags injectés par Docker (FLAG_0, FLAG_1, FLAG_2)
FLAG_0="${FLAG_0:-THM{DEFAULT_FLAG_0}}"
FLAG_1="${FLAG_1:-THM{DEFAULT_FLAG_1}}"
FLAG_2="${FLAG_2:-THM{DEFAULT_FLAG_2}}"
TTYD_PORT="${TTYD_PORT:-7700}"

echo "[*] Démarrage room web-vuln pour session: $SESSION_ID"

# --- Flag 0: dans un fichier caché ---
echo "$FLAG_0" > /var/www/html/.secret_flag
chmod 644 /var/www/html/.secret_flag

# --- Flag 1: injection SQL vulnérable ---
# Créer une base SQLite avec le flag
mkdir -p /var/db
cat > /tmp/init.sql << SQLEOF
CREATE TABLE IF NOT EXISTS users (id INTEGER PRIMARY KEY, username TEXT, password TEXT, role TEXT);
CREATE TABLE IF NOT EXISTS secret (id INTEGER PRIMARY KEY, flag TEXT);
INSERT INTO users VALUES (1,'admin','admin123','admin');
INSERT INTO users VALUES (2,'alice','password','user');
INSERT INTO users VALUES (3,'bob','qwerty','user');
INSERT INTO secret VALUES (1,'$FLAG_1');
SQLEOF
sqlite3 /var/db/app.db < /tmp/init.sql
chmod 777 /var/db/app.db

# --- Flag 2: dans un header HTTP ou cookie caché ---
# Sera servi via PHP

# --- Génération des pages PHP vulnérables ---

cat > /var/www/html/index.php << 'PHPEOF'
<?php
$flag2 = getenv('FLAG_2');
header("X-Challenge-Hint: Can you find the hidden flag?");
setcookie("admin_flag", $flag2, time()+3600, "/", "", false, false);
?>
<!DOCTYPE html>
<html>
<head><title>WebVuln Corp - Login</title>
<style>
body{font-family:sans-serif;background:#1a1a2e;color:#eee;display:flex;flex-direction:column;align-items:center;padding-top:80px;}
.card{background:#16213e;border:1px solid #0f3460;border-radius:10px;padding:32px;width:340px;}
h1{color:#e94560;margin-bottom:4px;font-size:22px;}
.sub{color:#888;font-size:13px;margin-bottom:24px;}
input{width:100%;padding:10px;background:#0f3460;border:1px solid #533483;border-radius:6px;color:#eee;margin-bottom:12px;box-sizing:border-box;}
button{width:100%;padding:10px;background:#e94560;border:none;border-radius:6px;color:#fff;font-weight:bold;cursor:pointer;}
.hint{margin-top:16px;font-size:12px;color:#666;text-align:center;}
a{color:#e94560;}
</style>
</head>
<body>
<div class="card">
  <h1>WebVuln Corp</h1>
  <div class="sub">🔒 Système de gestion interne</div>
  <?php if(isset($_GET['err'])) echo '<p style="color:#e94560">Identifiants invalides</p>'; ?>
  <form method="GET" action="search.php">
    <input name="user" placeholder="Nom d'utilisateur" required>
    <button type="submit">Rechercher un utilisateur</button>
  </form>
  <div class="hint">
    <a href="search.php">→ Recherche utilisateurs</a> |
    <a href="upload.php">→ Upload de fichiers</a>
  </div>
</div>
</body>
</html>
PHPEOF

cat > /var/www/html/search.php << 'PHPEOF'
<?php
$db = new SQLite3('/var/db/app.db');
$query = isset($_GET['user']) ? $_GET['user'] : '';
$results = [];
$error = null;
if ($query !== '') {
    try {
        // VULNERABLE: SQL injection intentionnelle
        $sql = "SELECT id, username, role FROM users WHERE username LIKE '%" . $query . "%'";
        $res = $db->query($sql);
        while ($row = $res->fetchArray(SQLITE3_ASSOC)) {
            $results[] = $row;
        }
    } catch (Exception $e) {
        $error = $e->getMessage();
    }
}
?>
<!DOCTYPE html>
<html>
<head><title>Recherche - WebVuln Corp</title>
<style>
body{font-family:sans-serif;background:#1a1a2e;color:#eee;padding:40px;}
h1{color:#e94560;}
input{padding:8px 14px;background:#0f3460;border:1px solid #533483;border-radius:6px;color:#eee;width:300px;}
button{padding:8px 16px;background:#e94560;border:none;border-radius:6px;color:#fff;cursor:pointer;margin-left:8px;}
table{border-collapse:collapse;margin-top:20px;width:100%;}
th,td{padding:10px 16px;border:1px solid #0f3460;text-align:left;}
th{background:#0f3460;color:#58a6ff;}
.error{color:#f85149;margin-top:10px;font-family:monospace;font-size:13px;}
.hint{color:#888;font-size:12px;margin-top:20px;}
a{color:#e94560;}
</style>
</head>
<body>
<h1>🔍 Recherche d'utilisateurs</h1>
<form>
  <input name="user" value="<?=htmlspecialchars($query)?>" placeholder="Entrez un nom...">
  <button type="submit">Rechercher</button>
</form>
<?php if ($error): ?>
<div class="error">Erreur SQL: <?=htmlspecialchars($error)?></div>
<?php endif; ?>
<?php if ($results): ?>
<table>
  <tr><th>ID</th><th>Utilisateur</th><th>Rôle</th></tr>
  <?php foreach($results as $r): ?>
  <tr><td><?=$r['id']?></td><td><?=$r['username']?></td><td><?=$r['role']?></td></tr>
  <?php endforeach; ?>
</table>
<?php elseif($query): ?>
<p>Aucun résultat.</p>
<?php endif; ?>
<div class="hint">
  Indice : Que se passe-t-il si vous tapez <code>' OR 1=1 --</code> ?<br>
  Il y aurait peut-être une table <code>secret</code> quelque part...
</div>
<p><a href="/">← Retour</a></p>
</body>
</html>
PHPEOF

cat > /var/www/html/upload.php << 'PHPEOF'
<?php
$flag0_hint = '';
$upload_msg = '';
if (isset($_FILES['file'])) {
    $name = $_FILES['file']['name'];
    // VULNERABLE: pas de vérification de type
    $dest = '/tmp/uploads/' . basename($name);
    @mkdir('/tmp/uploads', 0777, true);
    if (move_uploaded_file($_FILES['file']['tmp_name'], $dest)) {
        $upload_msg = "Fichier uploadé : /tmp/uploads/" . htmlspecialchars($name);
        if (preg_match('/\.php$/i', $name)) {
            $upload_msg .= "<br>⚠ Fichier PHP détecté ! Accessible à : /uploads/" . htmlspecialchars($name);
            @mkdir('/var/www/html/uploads', 0777, true);
            copy($dest, '/var/www/html/uploads/' . basename($name));
        }
    }
}
// Flag 0 est dans /.secret_flag
$flag0_hint = 'Il y a un fichier caché dans la racine web... (.secret_flag)';
?>
<!DOCTYPE html>
<html>
<head><title>Upload - WebVuln Corp</title>
<style>
body{font-family:sans-serif;background:#1a1a2e;color:#eee;padding:40px;}
h1{color:#e94560;}
.upload-box{background:#16213e;border:2px dashed #533483;border-radius:10px;padding:30px;max-width:400px;}
input[type=file]{margin:12px 0;color:#eee;}
button{padding:8px 16px;background:#e94560;border:none;border-radius:6px;color:#fff;cursor:pointer;}
.msg{margin-top:16px;padding:12px;background:#0f3460;border-radius:6px;font-family:monospace;font-size:13px;}
.hint{color:#888;font-size:12px;margin-top:20px;}
a{color:#e94560;}
</style>
</head>
<body>
<h1>📤 Upload de fichiers</h1>
<div class="upload-box">
  <form method="POST" enctype="multipart/form-data">
    <input type="file" name="file">
    <br>
    <button type="submit">Uploader</button>
  </form>
  <?php if($upload_msg): ?><div class="msg"><?=$upload_msg?></div><?php endif; ?>
</div>
<div class="hint">
  Hint: <?=$flag0_hint?><br>
  Hint: Certains serveurs n'appellent pas correctement <code>header("X-Secret")</code>...
</div>
<p><a href="/">← Retour</a></p>
</body>
</html>
PHPEOF

# Apache config
a2enmod rewrite
cat > /etc/apache2/sites-available/000-default.conf << 'APACHEEOF'
<VirtualHost *:80>
    DocumentRoot /var/www/html
    <Directory /var/www/html>
        Options Indexes FollowSymLinks
        AllowOverride All
        Require all granted
    </Directory>
    ErrorLog ${APACHE_LOG_DIR}/error.log
    CustomLog ${APACHE_LOG_DIR}/access.log combined
</VirtualHost>
APACHEEOF

# Passer le FLAG_2 à PHP via env
echo "SetEnv FLAG_2 $FLAG_2" >> /etc/apache2/apache2.conf

# Démarrer Apache
service apache2 start

echo "[*] Apache démarré (port 80)"
echo "[*] Flags injectés:"
echo "    FLAG_0 → /var/www/html/.secret_flag"
echo "    FLAG_1 → SQLite table 'secret'"
echo "    FLAG_2 → Cookie 'admin_flag'"

# Démarrer ttyd sur le port configuré
echo "[*] Démarrage ttyd sur port $TTYD_PORT"
exec ttyd \
    --port "$TTYD_PORT" \
    --credential "player:player" \
    --writable \
    bash

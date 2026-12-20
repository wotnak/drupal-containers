# The bundled farmOS application uses immutable site settings and OAuth keys.
''
  mkdir -p "$root/private_files/files" "$root/private_files/keys"
  site=$root/web/sites/default
  chmod u+w "$root" "$root/web/sites" "$site" "$site/default.settings.php"
  cat >> "$site/default.settings.php" <<'EOF'

  // Drupal private files live outside the document root.
  $settings['file_private_path'] = '/opt/farmos/private_files/files';
  $config['simple_oauth.settings']['public_key'] = '/opt/farmos/private_files/keys/public.key';
  $config['simple_oauth.settings']['private_key'] = '/opt/farmos/private_files/keys/private.key';
  EOF

  mkdir -p "$root/config/sync" "$site/files"
  # Drupal expects this marker even when sync storage is outside web/.
  printf 'Require all denied\n' > "$root/config/sync/.htaccess"
  install -m444 ${./settings.php} "$site/settings.php"
  install -m444 "$site/default.services.yml" "$site/services.yml"
  chmod 0555 "$root/web/sites" "$site"
  install -m755 ${./scripts/farmos-init} "$bin/farmos-init"
''

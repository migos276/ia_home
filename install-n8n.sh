#!/bin/bash

# Script d'installation et configuration n8n avec Nginx
# Pour Ubuntu/Debian

set -e

# Couleurs pour les messages
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo -e "${GREEN}=== Installation de n8n avec Nginx ===${NC}"

# Variables à personnaliser
read -p "Entrez votre nom de domaine (ex: ia.supahuman.site): " DOMAIN_NAME
read -p "Entrez votre email pour SSL (Let's Encrypt): " SSL_EMAIL
read -p "Port n8n (défaut: 5678): " N8N_PORT
N8N_PORT=${N8N_PORT:-5678}

echo -e "${YELLOW}Configuration:${NC}"
echo "Domaine: $DOMAIN_NAME"
echo "Email SSL: $SSL_EMAIL"
echo "Port n8n: $N8N_PORT"
read -p "Continuer? (y/n): " CONFIRM

if [ "$CONFIRM" != "y" ]; then
    echo "Installation annulée"
    exit 1
fi

# 1. Mise à jour du système
echo -e "${GREEN}[1/8] Mise à jour du système...${NC}"
sudo apt update && sudo apt upgrade -y

# 2. Installation de Node.js (v18 LTS)
echo -e "${GREEN}[2/8] Installation de Node.js...${NC}"
curl -fsSL https://deb.nodesource.com/setup_18.x | sudo -E bash -
sudo apt install -y nodejs

# Vérifier l'installation
node --version
npm --version

# 3. Installation de n8n globalement
echo -e "${GREEN}[3/8] Installation de n8n...${NC}"
sudo npm install -g n8n

# 4. Installation de Nginx
echo -e "${GREEN}[4/8] Installation de Nginx...${NC}"
sudo apt install -y nginx

# 5. Installation de Certbot pour SSL
echo -e "${GREEN}[5/8] Installation de Certbot...${NC}"
sudo apt install -y certbot python3-certbot-nginx

# 6. Création du service systemd pour n8n
echo -e "${GREEN}[6/8] Création du service systemd...${NC}"
sudo tee /etc/systemd/system/n8n.service > /dev/null <<EOF
[Unit]
Description=n8n - Workflow Automation
After=network.target

[Service]
Type=simple
User=$USER
Environment="N8N_PORT=$N8N_PORT"
Environment="N8N_PROTOCOL=https"
Environment="N8N_HOST=$DOMAIN_NAME"
Environment="WEBHOOK_URL=https://$DOMAIN_NAME/"
Environment="N8N_EDITOR_BASE_URL=https://$DOMAIN_NAME/"
ExecStart=/usr/bin/n8n start
Restart=on-failure
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF

# Recharger systemd
sudo systemctl daemon-reload

# Activer et démarrer n8n
sudo systemctl enable n8n
sudo systemctl start n8n

# Vérifier le statut
echo -e "${YELLOW}Statut de n8n:${NC}"
sudo systemctl status n8n --no-pager

# 7. Configuration de Nginx
echo -e "${GREEN}[7/8] Configuration de Nginx...${NC}"

# Sauvegarder la config par défaut
sudo cp /etc/nginx/sites-available/default /etc/nginx/sites-available/default.backup

# Créer la configuration Nginx
sudo tee /etc/nginx/sites-available/$DOMAIN_NAME > /dev/null <<'EOF'
# Configuration Nginx pour n8n
upstream n8n_backend {
    server 127.0.0.1:N8N_PORT_PLACEHOLDER;
    keepalive 64;
}

server {
    listen 80;
    listen [::]:80;
    server_name DOMAIN_PLACEHOLDER;

    # Redirection temporaire vers HTTPS (sera activée après SSL)
    # return 301 https://$server_name$request_uri;

    # Configuration temporaire avant SSL
    location / {
        proxy_pass http://n8n_backend;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-Forwarded-Host $host;
        proxy_set_header X-Forwarded-Port $server_port;
        
        # Timeouts
        proxy_connect_timeout 300;
        proxy_send_timeout 300;
        proxy_read_timeout 300;
        send_timeout 300;
        
        # Buffer settings
        proxy_buffering off;
        proxy_buffer_size 4k;
    }

    # Webhooks
    location ~ ^/webhook/(.*)$ {
        proxy_pass http://n8n_backend;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        
        proxy_buffering off;
        proxy_connect_timeout 300;
        proxy_send_timeout 300;
        proxy_read_timeout 300;
    }

    # Logs
    access_log /var/log/nginx/n8n_access.log;
    error_log /var/log/nginx/n8n_error.log;
}
EOF

# Remplacer les placeholders
sudo sed -i "s/DOMAIN_PLACEHOLDER/$DOMAIN_NAME/g" /etc/nginx/sites-available/$DOMAIN_NAME
sudo sed -i "s/N8N_PORT_PLACEHOLDER/$N8N_PORT/g" /etc/nginx/sites-available/$DOMAIN_NAME

# Activer le site
sudo ln -sf /etc/nginx/sites-available/$DOMAIN_NAME /etc/nginx/sites-enabled/

# Désactiver le site par défaut
sudo rm -f /etc/nginx/sites-enabled/default

# Tester la configuration
echo -e "${YELLOW}Test de la configuration Nginx...${NC}"
sudo nginx -t

# Redémarrer Nginx
sudo systemctl restart nginx

# 8. Configuration SSL avec Let's Encrypt
echo -e "${GREEN}[8/8] Configuration SSL...${NC}"
echo -e "${YELLOW}IMPORTANT: Assurez-vous que votre domaine $DOMAIN_NAME pointe vers cette IP${NC}"
echo -e "${YELLOW}IP du serveur: $(curl -s ifconfig.me)${NC}"
read -p "Le DNS est-il configuré? (y/n): " DNS_READY

if [ "$DNS_READY" = "y" ]; then
    echo -e "${GREEN}Installation du certificat SSL...${NC}"
    sudo certbot --nginx -d $DOMAIN_NAME --non-interactive --agree-tos -m $SSL_EMAIL
    
    # Activer le renouvellement automatique
    sudo systemctl enable certbot.timer
    
    echo -e "${GREEN}SSL configuré avec succès!${NC}"
else
    echo -e "${YELLOW}SSL non configuré. Vous pouvez le faire plus tard avec:${NC}"
    echo "sudo certbot --nginx -d $DOMAIN_NAME"
fi

# Configuration du firewall
echo -e "${GREEN}Configuration du firewall...${NC}"
sudo ufw allow 'Nginx Full'
sudo ufw allow OpenSSH
sudo ufw --force enable

# Afficher le résumé
echo -e "${GREEN}=== Installation terminée ===${NC}"
echo ""
echo -e "${GREEN}✓${NC} n8n installé et en cours d'exécution"
echo -e "${GREEN}✓${NC} Nginx configuré"
echo -e "${GREEN}✓${NC} Service systemd créé"
if [ "$DNS_READY" = "y" ]; then
    echo -e "${GREEN}✓${NC} SSL configuré"
fi
echo ""
echo -e "${YELLOW}URLs d'accès:${NC}"
if [ "$DNS_READY" = "y" ]; then
    echo "Interface n8n: https://$DOMAIN_NAME"
else
    echo "Interface n8n: http://$DOMAIN_NAME"
fi
echo ""
echo -e "${YELLOW}URLs des webhooks:${NC}"
echo "- Property Search: https://$DOMAIN_NAME/webhook/property-search"
echo "- Chatbot: https://$DOMAIN_NAME/webhook/chatbot"
echo "- Market Analysis: https://$DOMAIN_NAME/webhook/market-analysis"
echo "- Mortgage Calculator: https://$DOMAIN_NAME/webhook/mortgage-calculator"
echo ""
echo -e "${YELLOW}Commandes utiles:${NC}"
echo "- Statut n8n: sudo systemctl status n8n"
echo "- Redémarrer n8n: sudo systemctl restart n8n"
echo "- Logs n8n: sudo journalctl -u n8n -f"
echo "- Redémarrer Nginx: sudo systemctl restart nginx"
echo "- Logs Nginx: sudo tail -f /var/log/nginx/n8n_error.log"
echo ""
echo -e "${GREEN}Installation réussie!${NC}"
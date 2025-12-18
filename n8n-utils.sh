#!/bin/bash

# Scripts de maintenance pour n8n
# Sauvegardez ce fichier sous: /usr/local/bin/n8n-utils.sh
# Rendez-le exécutable: chmod +x /usr/local/bin/n8n-utils.sh

# Couleurs
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# ============================================
# 1. Vérifier le statut de tous les services
# ============================================
check_status() {
    echo -e "${BLUE}=== Statut des services ===${NC}"
    echo ""
    
    echo -e "${YELLOW}n8n:${NC}"
    sudo systemctl status n8n --no-pager | head -n 10
    echo ""
    
    echo -e "${YELLOW}Nginx:${NC}"
    sudo systemctl status nginx --no-pager | head -n 10
    echo ""
    
    echo -e "${YELLOW}Certificat SSL:${NC}"
    sudo certbot certificates
}

# ============================================
# 2. Redémarrer tous les services
# ============================================
restart_all() {
    echo -e "${BLUE}=== Redémarrage des services ===${NC}"
    
    echo -e "${YELLOW}Arrêt de n8n...${NC}"
    sudo systemctl stop n8n
    
    echo -e "${YELLOW}Redémarrage de Nginx...${NC}"
    sudo systemctl restart nginx
    
    echo -e "${YELLOW}Démarrage de n8n...${NC}"
    sudo systemctl start n8n
    
    sleep 3
    
    echo -e "${GREEN}Services redémarrés avec succès${NC}"
    check_status
}

# ============================================
# 3. Voir les logs en temps réel
# ============================================
view_logs() {
    echo -e "${BLUE}=== Logs n8n (Ctrl+C pour quitter) ===${NC}"
    sudo journalctl -u n8n -f --since "10 minutes ago"
}

view_nginx_logs() {
    echo -e "${BLUE}=== Logs Nginx (Ctrl+C pour quitter) ===${NC}"
    echo -e "${YELLOW}Fichier: /var/log/nginx/n8n_error.log${NC}"
    sudo tail -f /var/log/nginx/n8n_error.log
}

view_access_logs() {
    echo -e "${BLUE}=== Logs d'accès (dernières 50 lignes) ===${NC}"
    sudo tail -n 50 /var/log/nginx/n8n_access.log
}

# ============================================
# 4. Sauvegarder les workflows n8n
# ============================================
backup_workflows() {
    BACKUP_DIR="/home/$USER/n8n-backups"
    TIMESTAMP=$(date +%Y%m%d_%H%M%S)
    BACKUP_FILE="$BACKUP_DIR/n8n_backup_$TIMESTAMP.tar.gz"
    
    echo -e "${BLUE}=== Sauvegarde des workflows ===${NC}"
    
    # Créer le dossier de backup
    mkdir -p $BACKUP_DIR
    
    # Trouver le dossier .n8n
    N8N_DIR="/home/$USER/.n8n"
    
    if [ -d "$N8N_DIR" ]; then
        echo -e "${YELLOW}Compression de $N8N_DIR...${NC}"
        tar -czf $BACKUP_FILE -C /home/$USER .n8n
        
        echo -e "${GREEN}Sauvegarde créée: $BACKUP_FILE${NC}"
        echo -e "${YELLOW}Taille: $(du -h $BACKUP_FILE | cut -f1)${NC}"
        
        # Garder seulement les 10 dernières sauvegardes
        cd $BACKUP_DIR
        ls -t n8n_backup_*.tar.gz | tail -n +11 | xargs -r rm
        
        echo -e "${GREEN}Anciennes sauvegardes nettoyées${NC}"
    else
        echo -e "${RED}Dossier n8n introuvable: $N8N_DIR${NC}"
    fi
}

# ============================================
# 5. Restaurer une sauvegarde
# ============================================
restore_workflows() {
    BACKUP_DIR="/home/$USER/n8n-backups"
    
    echo -e "${BLUE}=== Restauration des workflows ===${NC}"
    
    # Lister les sauvegardes disponibles
    echo -e "${YELLOW}Sauvegardes disponibles:${NC}"
    ls -lht $BACKUP_DIR/n8n_backup_*.tar.gz 2>/dev/null | nl
    
    read -p "Entrez le numéro de la sauvegarde à restaurer: " BACKUP_NUM
    
    BACKUP_FILE=$(ls -t $BACKUP_DIR/n8n_backup_*.tar.gz | sed -n "${BACKUP_NUM}p")
    
    if [ -z "$BACKUP_FILE" ]; then
        echo -e "${RED}Sauvegarde invalide${NC}"
        exit 1
    fi
    
    echo -e "${YELLOW}Restauration de: $BACKUP_FILE${NC}"
    read -p "Confirmer? (y/n): " CONFIRM
    
    if [ "$CONFIRM" = "y" ]; then
        # Arrêter n8n
        sudo systemctl stop n8n
        
        # Sauvegarder l'état actuel
        backup_workflows
        
        # Restaurer
        tar -xzf $BACKUP_FILE -C /home/$USER
        
        # Redémarrer
        sudo systemctl start n8n
        
        echo -e "${GREEN}Restauration terminée${NC}"
    fi
}

# ============================================
# 6. Mettre à jour n8n
# ============================================
update_n8n() {
    echo -e "${BLUE}=== Mise à jour de n8n ===${NC}"
    
    # Sauvegarder avant la mise à jour
    backup_workflows
    
    echo -e "${YELLOW}Version actuelle:${NC}"
    n8n --version
    
    echo -e "${YELLOW}Mise à jour...${NC}"
    sudo npm install -g n8n@latest
    
    echo -e "${YELLOW}Nouvelle version:${NC}"
    n8n --version
    
    # Redémarrer
    sudo systemctl restart n8n
    
    echo -e "${GREEN}Mise à jour terminée${NC}"
}

# ============================================
# 7. Renouveler le certificat SSL
# ============================================
renew_ssl() {
    echo -e "${BLUE}=== Renouvellement SSL ===${NC}"
    
    echo -e "${YELLOW}Test du renouvellement...${NC}"
    sudo certbot renew --dry-run
    
    echo ""
    read -p "Renouveler maintenant? (y/n): " CONFIRM
    
    if [ "$CONFIRM" = "y" ]; then
        sudo certbot renew
        sudo systemctl reload nginx
        echo -e "${GREEN}Certificat renouvelé${NC}"
    fi
}

# ============================================
# 8. Vérifier la configuration Nginx
# ============================================
check_nginx() {
    echo -e "${BLUE}=== Test configuration Nginx ===${NC}"
    sudo nginx -t
    
    if [ $? -eq 0 ]; then
        echo -e "${GREEN}Configuration valide${NC}"
        read -p "Recharger Nginx? (y/n): " CONFIRM
        if [ "$CONFIRM" = "y" ]; then
            sudo systemctl reload nginx
            echo -e "${GREEN}Nginx rechargé${NC}"
        fi
    else
        echo -e "${RED}Erreur dans la configuration${NC}"
    fi
}

# ============================================
# 9. Afficher les URLs des webhooks
# ============================================
show_webhooks() {
    DOMAIN=$(grep "server_name" /etc/nginx/sites-enabled/* | grep -v "#" | head -1 | awk '{print $2}' | cut -d';' -f1)
    
    echo -e "${BLUE}=== URLs des Webhooks ===${NC}"
    echo ""
    echo -e "${GREEN}Domaine:${NC} $DOMAIN"
    echo ""
    echo -e "${YELLOW}Workflows disponibles:${NC}"
    echo "1. Property Search:    https://$DOMAIN/webhook/property-search"
    echo "2. Chatbot:            https://$DOMAIN/webhook/chatbot"
    echo "3. Market Analysis:    https://$DOMAIN/webhook/market-analysis"
    echo "4. Mortgage Calculator: https://$DOMAIN/webhook/mortgage-calculator"
    echo ""
    echo -e "${YELLOW}Interface n8n:${NC}"
    echo "   https://$DOMAIN"
}

# ============================================
# 10. Tester les webhooks
# ============================================
test_webhooks() {
    DOMAIN=$(grep "server_name" /etc/nginx/sites-enabled/* | grep -v "#" | head -1 | awk '{print $2}' | cut -d';' -f1)
    
    echo -e "${BLUE}=== Test des Webhooks ===${NC}"
    echo ""
    
    # Test du chatbot
    echo -e "${YELLOW}Test du chatbot...${NC}"
    curl -X POST "https://$DOMAIN/webhook/chatbot" \
         -H "Content-Type: application/json" \
         -d '{"message":"Bonjour","userId":"test"}' \
         2>/dev/null | jq '.' || echo "Erreur"
    
    echo ""
    echo -e "${GREEN}Test terminé${NC}"
}

# ============================================
# 11. Monitorer les performances
# ============================================
monitor_performance() {
    echo -e "${BLUE}=== Monitoring des performances ===${NC}"
    echo ""
    
    echo -e "${YELLOW}CPU et Mémoire:${NC}"
    ps aux | grep n8n | grep -v grep
    
    echo ""
    echo -e "${YELLOW}Connexions actives:${NC}"
    sudo netstat -an | grep :5678 | wc -l
    
    echo ""
    echo -e "${YELLOW}Espace disque:${NC}"
    df -h | grep -E "Filesystem|/dev"
    
    echo ""
    echo -e "${YELLOW}Charge système:${NC}"
    uptime
}

# ============================================
# Menu principal
# ============================================
show_menu() {
    echo ""
    echo -e "${BLUE}╔════════════════════════════════════════╗${NC}"
    echo -e "${BLUE}║    Utilitaires de maintenance n8n     ║${NC}"
    echo -e "${BLUE}╚════════════════════════════════════════╝${NC}"
    echo ""
    echo "1)  Vérifier le statut"
    echo "2)  Redémarrer tous les services"
    echo "3)  Voir les logs n8n"
    echo "4)  Voir les logs Nginx"
    echo "5)  Voir les logs d'accès"
    echo "6)  Sauvegarder les workflows"
    echo "7)  Restaurer une sauvegarde"
    echo "8)  Mettre à jour n8n"
    echo "9)  Renouveler le SSL"
    echo "10) Vérifier config Nginx"
    echo "11) Afficher les URLs webhooks"
    echo "12) Tester les webhooks"
    echo "13) Monitorer les performances"
    echo "0)  Quitter"
    echo ""
}

# Boucle principale
while true; do
    show_menu
    read -p "Choisissez une option: " choice
    
    case $choice in
        1) check_status ;;
        2) restart_all ;;
        3) view_logs ;;
        4) view_nginx_logs ;;
        5) view_access_logs ;;
        6) backup_workflows ;;
        7) restore_workflows ;;
        8) update_n8n ;;
        9) renew_ssl ;;
        10) check_nginx ;;
        11) show_webhooks ;;
        12) test_webhooks ;;
        13) monitor_performance ;;
        0) echo -e "${GREEN}Au revoir!${NC}"; exit 0 ;;
        *) echo -e "${RED}Option invalide${NC}" ;;
    esac
    
    read -p "Appuyez sur Entrée pour continuer..."
done
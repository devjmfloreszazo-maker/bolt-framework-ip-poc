# Keycloak con el realm boltf horneado, para Azure Container Apps.
# Se ejecuta en modo dev (PoC) detras del ingress (TLS) de Container Apps.
FROM quay.io/keycloak/keycloak:26.0
COPY identity/boltf-realm.json /opt/keycloak/data/import/boltf-realm.json
ENTRYPOINT ["/opt/keycloak/bin/kc.sh"]
CMD ["start-dev", "--http-port=8080", "--import-realm"]

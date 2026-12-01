#!/bin/sh
# Legt auf dem Server die Demo Konten im Realm hse an (Keycloak muss laufen).
# Aufruf im Ordner Deployment:  ./scripts/create-demo-users.sh
#
# Warum ein Skript und nicht in hse-realm.json: Das Repo ist öffentlich, Passwörter dürfen
# dort nicht stehen. Hier werden sie beim Ausführen eingetippt und nirgends gespeichert.
# kcadm.sh ist das Kommandozeilen Werkzeug von Keycloak. Es läuft im Keycloak Container und
# spricht direkt mit keycloak:8080, also nicht über Caddy (dort ist /admin gesperrt).
# Bereits vorhandene Konten werden übersprungen, das Skript kann mehrmals laufen.
set -eu

# Zum Testen lässt sich der Aufruf von kcadm.sh über die Variable KCADM ersetzen.
KCADM=${KCADM:-"docker compose --env-file .env.bwcloud exec -T keycloak /opt/keycloak/bin/kcadm.sh"}
REALM=hse

# Passwörter abfragen, ohne sie im Terminal anzuzeigen (stty -echo)
ask_secret() {
    printf '%s: ' "$1" >&2
    stty -echo 2>/dev/null || true
    read -r value
    stty echo 2>/dev/null || true
    printf '\n' >&2
    printf '%s' "$value"
}

ADMIN_PASSWORD=$(ask_secret "Keycloak Admin Passwort (KC_ADMIN_PASSWORD aus .env.bwcloud)")
DEMO_PASSWORD=$(ask_secret "Neues Passwort für alle Demo Konten")
DEMO_PASSWORD_REPEAT=$(ask_secret "Passwort wiederholen")
if [ "$DEMO_PASSWORD" != "$DEMO_PASSWORD_REPEAT" ]; then
    echo "Die Passwörter stimmen nicht überein, nichts angelegt." >&2
    exit 1
fi

# Am Master Realm als admin anmelden. kcadm merkt sich das Token für die nächsten Befehle.
$KCADM config credentials --server http://localhost:8080 --realm master \
    --user admin --password "$ADMIN_PASSWORD" >/dev/null

# Ein Konto anlegen: Benutzername, Vorname, Nachname, Gruppe (leer = keine Gruppe, also keine Rolle)
create_user() {
    username=$1 first=$2 last=$3 group=$4

    # Gibt es das Konto schon? kcadm liefert dann eine Liste mit der id.
    if $KCADM get users -r "$REALM" -q exact=true -q username="$username" --fields id | grep -q '"id"'; then
        echo "übersprungen: $username (gibt es schon)"
        return
    fi

    # Vorname, Nachname und E-Mail müssen gesetzt sein, sonst fragt Keycloak beim ersten Login danach.
    # example.org ist eine reservierte Domain, die Mails landen ohnehin nur in MailHog.
    if [ -n "$group" ]; then
        groups="[\"/$group\"]"
    else
        groups="[]"
    fi
    $KCADM create users -r "$REALM" \
        -s username="$username" -s enabled=true \
        -s firstName="$first" -s lastName="$last" \
        -s email="$username@example.org" -s emailVerified=true \
        -s "groups=$groups" >/dev/null
    $KCADM set-password -r "$REALM" --username "$username" --new-password "$DEMO_PASSWORD"
    echo "angelegt:     $username ($first $last, Gruppe: ${group:-keine})"
}

# Mehrere Professoren, damit man live testen kann, ob Einträge der anderen im Kalender erscheinen
create_user demo-prof1       Paul   Albrecht professors
create_user demo-prof2       Petra  Brandt   professors
create_user demo-prof3       Peter  Conrad   professors
create_user demo-sekretariat Sarah  Seidel   staff
create_user demo-dekanat     Daniel Decker   dekanat
create_user demo-gast        Gustav Gast     ""

echo "Fertig. Anmelden über die Startseite des Frontends."

#!/usr/bin/env python3
"""Le site, vu depuis le simulateur pendant l'essai des rappels (lancer.sh).

Le pare-feu du site coupe les pages PHP aux machines de GitHub : un rendez-vous demandé par l'appli (flux.php?id=...) n'y
arrive jamais. Ce serveur prend la place du site sur le Mac de l'essai (/etc/hosts, certificat fait pour l'occasion) :
  - un fichier fixe est relu sur le vrai site et rendu tel quel, avec ses en-têtes ;
  - flux.php?id=... est fabriqué ici, comme le serveur le fabrique (lignes repliées, échappements, gzip, mêmes en-têtes) ;
  - api.php ne répond pas, comme avec le pare-feu.
Usage : serveur.py ADRESSE_DU_SITE DOSSIER (evenements.json, serveur.pem, serveur.key)
"""
import datetime
import gzip
import http.server
import json
import os
import ssl
import subprocess
import sys
import threading
import urllib.parse
import zoneinfo

HOTE = 'caluire-et-sortir.fr'
ADRESSE, DOSSIER = sys.argv[1], sys.argv[2]
PARIS = zoneinfo.ZoneInfo('Europe/Paris')
with open(os.path.join(DOSSIER, 'evenements.json'), encoding='utf-8') as f:
    AGENDA = json.load(f)
CACHE, VERROU = {}, threading.Lock()
# propres à une liaison, ou qui enverraient le simulateur ailleurs que sur ce serveur
PAS_RENDUS = {'connection', 'keep-alive', 'transfer-encoding', 'content-length', 'alt-svc', 'date', 'server', 'upgrade'}


def echappe(s):
    return (s.replace('\\', '\\\\').replace(';', '\\;').replace(',', '\\,').replace('\r\n', '\\n').replace('\n', '\\n'))


def plie(ligne):
    """Lignes de 75 octets au plus, sans couper un caractère."""
    sortie, cour, limite = [], '', 75
    for c in ligne:
        if len((cour + c).encode()) > limite:
            sortie.append(cour)
            cour, limite = '', 74
        cour += c
    return '\r\n '.join(sortie + [cour])


def instant(s):
    d = datetime.datetime.fromisoformat(s)
    return d if d.tzinfo else d.replace(tzinfo=PARIS)


def utc(d):
    return d.astimezone(datetime.timezone.utc).strftime('%Y%m%dT%H%M%SZ')


def ics(e):
    debut, fin = instant(e['debut']), instant(e['fin']) if e.get('fin') else None
    lignes = ['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//Caluire-et-Sortir//FR', 'CALSCALE:GREGORIAN', 'METHOD:PUBLISH',
              'X-WR-CALNAME:Caluire-et-Sortir', 'X-WR-TIMEZONE:Europe/Paris', 'BEGIN:VEVENT',
              'UID:' + e['id'] + '@agenda-caluire.geoffroykrief.fr', 'DTSTAMP:' + utc(datetime.datetime.now(PARIS))]
    if e.get('journee'):
        lignes += ['DTSTART;VALUE=DATE:' + debut.strftime('%Y%m%d'),
                   'DTEND;VALUE=DATE:' + ((fin or debut) + datetime.timedelta(days=1)).strftime('%Y%m%d')]
    else:
        lignes += ['DTSTART:' + utc(debut)] + (['DTEND:' + utc(fin)] if fin and fin > debut else [])
    lignes.append('SUMMARY:' + echappe(e['titre']))
    if e.get('lieu'):
        lignes.append('LOCATION:' + echappe(e['lieu']))
    texte = (e.get('resume') or '').strip()
    if e.get('lien'):
        texte += ('\n\n' if texte else '') + 'Plus d’informations : ' + e['lien']
    texte += ('\n' if texte else '') + 'Source : ' + str(e.get('source') or '')
    lignes.append('DESCRIPTION:' + echappe(texte))
    if str(e.get('lien') or '').startswith('https://'):
        lignes.append('URL:' + e['lien'])
    lignes += ['END:VEVENT', 'END:VCALENDAR']
    return ('\r\n'.join(plie(l) for l in lignes) + '\r\n').encode()


def du_site(chemin, entetes):
    """Le fichier fixe tel que le vrai site le rend : (code, en-têtes, corps encore compressé)."""
    cle = (chemin, tuple(sorted(entetes.items())))
    with VERROU:
        if cle in CACHE:
            return CACHE[cle]
    commande = ['curl', '--silent', '--show-error', '--max-time', '25', '--resolve', f'{HOTE}:443:{ADRESSE}', '--dump-header', '-']
    for nom, valeur in entetes.items():
        commande += ['--header', f'{nom}: {valeur}']
    r = subprocess.run(commande + [f'https://{HOTE}{chemin}'], capture_output=True)
    if r.returncode != 0:
        raise OSError(f'curl {r.returncode} {r.stderr.decode()[:200]}')
    tete, corps = r.stdout.split(b'\r\n\r\n', 1)
    lignes = tete.decode('latin-1').split('\r\n')
    rendus = [tuple(x.strip() for x in l.split(':', 1)) for l in lignes[1:] if ':' in l]
    reponse = (int(lignes[0].split()[1]), [(n, v) for n, v in rendus if n.lower() not in PAS_RENDUS], corps)
    if reponse[0] == 200:
        with VERROU:
            CACHE[cle] = reponse
    return reponse


class Site(http.server.BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'

    def rendre(self, code, entetes, corps):
        self.send_response(code)
        for nom, valeur in entetes:
            self.send_header(nom, valeur)
        self.send_header('Content-Length', str(len(corps)))
        self.end_headers()
        if self.command != 'HEAD':
            self.wfile.write(corps)

    def do_GET(self):
        adresse = urllib.parse.urlsplit(self.path)
        if adresse.path == '/flux.php':
            voulu = urllib.parse.parse_qs(adresse.query).get('id', [''])[0]
            e = next((x for x in AGENDA['evenements'] if x['id'] == voulu), None)
            if e is None:
                self.rendre(404, [('Content-Type', 'text/plain; charset=utf-8')], "Ce rendez-vous n'est plus à l'agenda.\n".encode())
                return
            entetes, corps = [('Content-Type', 'text/calendar; charset=utf-8'),
                              ('Content-Disposition', f'inline; filename="rendez-vous-{voulu}.ics"'),
                              ('Vary', 'Accept-Encoding'), ('X-Robots-Tag', 'noindex')], ics(e)
            if 'gzip' in self.headers.get('Accept-Encoding', ''):
                corps = gzip.compress(corps, 6)
                entetes += [('Cache-Control', 'private, max-age=900'), ('Content-Encoding', 'gzip')]
            else:
                entetes += [('Cache-Control', 'public, max-age=900')]
            self.rendre(200, entetes, corps)
            return
        if adresse.path.endswith('.php'):
            self.close_connection = True
            return
        gardes = {n: self.headers[n] for n in ('User-Agent', 'Accept', 'Accept-Encoding', 'Range') if self.headers.get(n)}
        try:
            self.rendre(*du_site(self.path, gardes))
        except (OSError, ValueError) as erreur:
            self.log_message('%s : %s', self.path, erreur)
            self.close_connection = True

    do_HEAD = do_GET

    def do_POST(self):
        self.close_connection = True


serveur = http.server.ThreadingHTTPServer(('0.0.0.0', int(os.environ.get('PORT', '443'))), Site)
contexte = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
contexte.load_cert_chain(os.path.join(DOSSIER, 'serveur.pem'), os.path.join(DOSSIER, 'serveur.key'))
serveur.socket = contexte.wrap_socket(serveur.socket, server_side=True, do_handshake_on_connect=False)
serveur.serve_forever()

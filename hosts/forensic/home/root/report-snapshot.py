"""Produce an explicitly incomplete report after an interrupted investigation.

One bounded evidence packet, one model response, no tools or agent sessions.
Model text is rendered as escaped Typst strings, never executed as markup.
"""
import argparse
import json
import os
from pathlib import Path
import subprocess
import urllib.request


def evidence_packet(case):
    candidates = [case / 'analysis/CASE.md', case / 'analysis/inventory.md']
    candidates += sorted((case / 'analysis/findings').glob('**/*.md'))
    candidates += [case / 'analysis/timeline.csv']
    candidates += sorted((case / 'analysis/work/mine').glob('*.txt'))
    packet, remaining = [], 90000
    for path in candidates:
        if remaining <= 0:
            break
        if not path.is_file() or path.is_symlink():
            continue
        # Bound both disk reads and model context; retain provenance and make
        # truncation explicit rather than implying full source coverage.
        limit = min(2000 if path.parent.name == 'mine' else 6000, remaining)
        with path.open(errors='replace') as stream:
            text = stream.read(limit + 1)
        packet.append({'id': str(path.relative_to(case)),
                       'excerpt': text[:limit], 'truncated': len(text) > limit})
        remaining -= min(len(text), limit)
    return packet


def validate(report, packet):
    if not isinstance(report, dict):
        raise ValueError('Report must be a JSON object')
    for key in ('title', 'summary'):
        if not isinstance(report.get(key), str) or not report[key].strip():
            raise ValueError('Missing report ' + key)
    sources = {item['id'] for item in packet}
    findings = report.get('findings')
    if not isinstance(findings, list) or not findings:
        raise ValueError('Report must contain sourced observations')
    for finding in findings:
        for key in ('title', 'observation', 'interpretation', 'confidence'):
            if not isinstance(finding.get(key), str) or not finding[key].strip():
                raise ValueError('Missing finding ' + key)
        refs = finding.get('sources')
        if not isinstance(refs, list) or not refs or any(ref not in sources for ref in refs):
            raise ValueError('Finding cites missing or unknown evidence')
    for key in ('limitations', 'next_steps'):
        if not isinstance(report.get(key), list) or not report[key] or not all(
                isinstance(item, str) and item.strip() for item in report[key]):
            raise ValueError('Missing report ' + key)
    return report


def render(report, packet, reviewed=False):
    def text(value):
        return '#text(' + json.dumps(value, ensure_ascii=False) + ')\n\n'

    def heading(value, level=1):
        return '#heading(level: ' + str(level) + ', ' + json.dumps(value, ensure_ascii=False) + ')\n'

    output = '#set page(margin: 2cm, numbering: "1")\n#set text(size: 10pt, lang: "fr")\n'
    output += heading(report['title'])
    output += text('SYNTHÈSE PARTIELLE — INVESTIGATION NON TERMINÉE. '
                   'Ce document résume des extraits de résultats existants après '
                   'l’échec de la session autonome. Il ne valide pas les analyses '
                   'manquantes et ne constitue pas un certificat d’absence de compromission.')
    if not reviewed:
        output += text('SYNTHÈSE AUTOMATIQUE À RELIRE : les références ont été contrôlées, '
                       'mais pas l’exactitude des interprétations du modèle. '
                       'Vérifier les affirmations contre les sources avant toute décision.')
    output += heading('Synthèse') + text(report['summary'])
    output += heading('Observations et interprétations')
    for number, item in enumerate(report['findings'], 1):
        output += heading(f"{number}. {item['title']}", 2)
        output += text(item['observation']) + text('Interprétation : ' + item['interpretation'])
        output += text('Confiance : ' + item['confidence'])
        output += text('Sources : ' + '; '.join(item['sources']))
    for title, key in [('Limites et contrôles manquants', 'limitations'), ('Actions recommandées', 'next_steps')]:
        output += heading(title)
        for item in report[key]:
            output += text('• ' + item)
    output += heading('Traçabilité des extraits examinés')
    output += text('Les extraits exacts sont conservés dans evidence-packet.json à côté du PDF. '
                   'Les fichiers de travail cités sont des résultats dérivés ; '
                   'les affirmations importantes doivent être rapprochées des artefacts originaux.')
    for item in packet:
        output += text(item['id'] + (' — extrait tronqué' if item['truncated'] else ' — extrait complet'))
    return output


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--case', type=Path, default=Path('/shared'))
    parser.add_argument('--base-url', default='http://127.0.0.1:11435/v1')
    args = parser.parse_args()
    key = os.environ.get('CORUSCANT_API_KEY', '')
    key_file = Path('/run/coruscant/api-key')
    if not key and key_file.exists():
        key = key_file.read_text().strip()

    def request(endpoint, data=None):
        req = urllib.request.Request(args.base_url.rstrip('/') + endpoint,
              data=None if data is None else json.dumps(data).encode(),
              headers={'Content-Type': 'application/json', 'Authorization': 'Bearer ' + key})
        with urllib.request.urlopen(req, timeout=1800) as response:
            return json.load(response)

    models = request('/models')['data']
    model_file = Path('/run/coruscant/model')
    model = model_file.read_text().strip() if model_file.exists() else models[0]['id']
    packet = evidence_packet(args.case)
    if not packet:
        raise ValueError('No analysis evidence available for a report')
    report_dir = args.case / 'report'
    report_dir.mkdir(exist_ok=True)
    # Never overwrite an analyst report with a fallback synthesis.
    (report_dir / 'evidence-packet.json').write_text(json.dumps(packet, ensure_ascii=False, indent=2))
    prompt = ('Write a substantive French DFIR synthesis using ONLY these evidence excerpts. '
              'The investigation failed before completion: distinguish facts from hypotheses, '
              'do not claim unperformed cross-validation, absence of compromise, or exfiltration '
              'based only on USB activity. Resolve no timestamp conflict by invention. '
              'Output ONLY JSON with title:string, summary:string, findings:[{title,observation,'
              'interpretation,confidence,sources:[exact evidence id]}], limitations:[string], '
              'next_steps:[string]. Each observation must cite an included evidence id. '
              'Document truncation and uncertainties. No tools, no further investigation.\n' + json.dumps(packet))
    payload = {'model': model, 'messages': [{'role': 'user', 'content': prompt}],
               'max_tokens': 8000, 'stream': False}
    # Only Strata is known to accept these extensions. Other compatible servers
    # receive the standard request fields.
    try:
        health_url = args.base_url.rsplit('/v1', 1)[0] + '/health'
        req = urllib.request.Request(health_url, headers={'Authorization': 'Bearer ' + key})
        with urllib.request.urlopen(req, timeout=5) as response:
            if json.load(response).get('service') == 'strata':
                payload.update(reasoning_effort='none', chat_template_kwargs={'enable_thinking': False})
    except (OSError, ValueError):
        pass
    response = request('/chat/completions', payload)
    choice = response['choices'][0]
    if choice.get('finish_reason') != 'stop':
        raise ValueError('Report response did not complete')
    answer = choice['message'].get('content') or ''
    if answer.lstrip().startswith('```'):
        answer = '\n'.join(answer.strip().splitlines()[1:-1])
    report = validate(json.loads(answer), packet)
    (report_dir / 'partial-report.json').write_text(json.dumps(report, ensure_ascii=False, indent=2))
    source = report_dir / 'partial-report.typ'
    pdf = report_dir / 'partial-report.pdf'
    source.write_text(render(report, packet))
    subprocess.run(['typst', 'compile', str(source), str(pdf)], check=True)
    subprocess.run(['pdfinfo', str(pdf)], check=True, stdout=subprocess.DEVNULL)
    print('dfir-autonomous: partial synthesis saved to ' + str(pdf))


if __name__ == '__main__':
    main()

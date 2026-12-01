"""Importa, prueba y exporta REE con un perfil aislado."""
import argparse, os, subprocess, tempfile
from pathlib import Path

def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--godot', required=True)
    p.add_argument('--pruebas', action='store_true')
    p.add_argument('--exportar', action='store_true')
    a = p.parse_args()
    root = Path(__file__).resolve().parents[1]
    logs = root/'dist/verificacion'
    logs.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='ree_publico_') as profile:
        env = dict(os.environ, APPDATA=profile, XDG_DATA_HOME=profile)
        def run(name, args):
            r = subprocess.run([a.godot,'--headless','--path',str(root),*args],capture_output=True,env=env,timeout=600)
            text = (r.stdout+r.stderr).decode('utf-8',errors='replace')
            (logs/(name+'.log')).write_text(text,encoding='utf-8')
            if r.returncode or 'SCRIPT ERROR' in text or 'ERROR:' in text:
                raise SystemExit(name+' falló. Revisa '+str(logs/(name+'.log')))
            print(name+': OK')
        run('importacion',['--editor','--import'])
        if a.pruebas:
            for name in ['prueba_geometria','prueba_recursos','prueba_temas']:
                run(name,['--script','res://ree_externo/'+name+'.gd','--','--sin-api'])
        if a.exportar:
            run('exportacion',['--export-release','Windows Desktop',str(root/'dist/RottenEarthEditor.exe')])

if __name__ == '__main__':
    main()

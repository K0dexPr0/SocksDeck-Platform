#!/opt/socksdeck-manager/.venv313/bin/python

if __name__ == "__main__":
    import bjoern
    import socksdeckpanel
    bjoern.run(wsgi_app=socksdeckpanel.create_app(), host="127.0.0.1", port=9000)

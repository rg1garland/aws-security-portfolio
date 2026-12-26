"""Cybersecurity portfolio landing page.

The page is static: no user input, no environment reads, no external assets.
"""

import base64
import hashlib
from html import escape

from fastapi import FastAPI, Request
from fastapi.responses import HTMLResponse

# (NIST SP 800-53 Rev. 5, NIST SP 800-171 Rev. 2, implementation, status)
CONTROLS = [
    ("AC-6", "3.1.5", "Non-root container (UID 10001)", "Coded"),
    ("CM-2", "3.4.1", "Versioned Dockerfile, pinned direct dependencies", "Coded"),
    ("CM-7", "3.4.6", "Slim multi-stage image, API docs disabled", "Coded"),
    ("SI-11", "No direct equivalent", "Debug off, no stack traces", "Coded"),
    ("IA-5(7)", "No direct equivalent", "No embedded credentials", "Coded"),
    ("AC-6", "3.1.5", "Scoped IAM roles for cluster, nodes, CNI and flow logs", "Partly evidenced"),
    ("SC-28", "3.13.16", "Encrypted Terraform state and Kubernetes secrets", "Partly evidenced"),
    ("SC-7", "3.13.1", "Private nodes and default-deny NetworkPolicy", "Partly evidenced"),
    ("SC-8", "3.13.8", "TLS in transit", "Planned"),
    ("AU-2, AU-12", "3.3.1", "EKS audit logs and VPC flow logs", "Partly evidenced"),
    ("RA-5", "3.11.2", "Image scanning on push", "Partly evidenced"),
]

CSS = """
:root { color-scheme: light dark; --accent: #2f6fdb; --line: #8884; }
* { box-sizing: border-box; }
body { margin: 0; font: 16px/1.6 system-ui, sans-serif; }
main { max-width: 60rem; margin: 0 auto; padding: 2rem 1.25rem; }
h1 { font-size: 1.8rem; line-height: 1.25; margin: 0.25rem 0 1rem; }
h2 { margin-top: 2.5rem; font-size: 1.25rem; }
.kicker { color: var(--accent); font-weight: 600; margin: 0; }
.scroll { overflow-x: auto; }
table { border-collapse: collapse; width: 100%; font-size: 0.95rem; }
th, td { border: 1px solid var(--line); padding: 0.5rem 0.75rem; text-align: left; }
th { background: #8882; }
.status { font-weight: 600; white-space: nowrap; }
.coded { color: var(--accent); }
.partly { color: #1f8a4c; }
.planned { color: #a86b00; }
footer { margin-top: 2.5rem; font-size: 0.85rem; opacity: 0.8; }
"""


def _render_rows() -> str:
    rows = []
    for nist_53, nist_171, implementation, status in CONTROLS:
        rows.append(
            "<tr>"
            f"<td>{escape(nist_53)}</td>"
            f"<td>{escape(nist_171)}</td>"
            f"<td>{escape(implementation)}</td>"
            f'<td class="status {status.split()[0].lower()}">{escape(status)}</td>'
            "</tr>"
        )
    return "\n".join(rows)


PAGE = f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>AWS + Kubernetes Security Portfolio</title>
<style>{CSS}</style>
</head>
<body>
<main>
<p class="kicker">AWS + Kubernetes Security Portfolio</p>
<h1>U.S. Citizen | Willing to undergo a clearance investigation</h1>
<p>A hands-on project that builds, hardens and documents a small cloud workload,
then maps each security control to the frameworks used in federal and defense work.</p>

<h2>Project overview</h2>
<ul>
<li><strong>Application:</strong> FastAPI service in a minimal, non-root container (built).</li>
<li><strong>Infrastructure:</strong> Terraform with encrypted remote state and scoped IAM roles, some using AWS managed policies (deployed for a demo, then destroyed).</li>
<li><strong>Orchestration:</strong> Amazon EKS, run in short demo-and-destroy windows (cluster deployed, then destroyed; this app was not captured running in it).</li>
</ul>

<h2>Control mapping</h2>
<p>Coded: in the repository, not shown running. Partly evidenced: deployed, and an export
supports part of the control. Planned: not started.</p>
<div class="scroll">
<table>
<thead>
<tr><th>NIST SP 800-53 Rev. 5</th><th>NIST SP 800-171 Rev. 2 (CMMC L2)</th><th>Implementation</th><th>Status</th></tr>
</thead>
<tbody>
{_render_rows()}
</tbody>
</table>
</div>

<h2>Cost control</h2>
<p>Cloud resources are created for a demo and then removed with
<code>terraform destroy</code>, followed by a check for leftovers.</p>

<footer>Personal demonstration project. It is not a CMMC assessment or certification.
CMMC Level 2 assesses against NIST SP 800-171 Rev. 2.</footer>
</main>
</body>
</html>
"""

_CSS_HASH = base64.b64encode(hashlib.sha256(CSS.encode()).digest()).decode()

SECURITY_HEADERS = {
    "Content-Security-Policy": (
        f"default-src 'none'; style-src 'sha256-{_CSS_HASH}'; "
        "base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
    ),
    "X-Content-Type-Options": "nosniff",
    "X-Frame-Options": "DENY",
    "Referrer-Policy": "no-referrer",
}

app = FastAPI(debug=False, docs_url=None, redoc_url=None, openapi_url=None)


@app.middleware("http")
async def add_security_headers(request: Request, call_next):
    response = await call_next(request)
    response.headers.update(SECURITY_HEADERS)
    return response


@app.get("/health")
async def health() -> dict[str, str]:
    return {"status": "ok"}


@app.get("/", response_class=HTMLResponse)
async def index() -> str:
    return PAGE

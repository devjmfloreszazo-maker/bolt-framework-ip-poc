// jwt.mjs — validacion de JWT RS256 contra un JWKS (el camino exacto de Keycloak).
//
// El servicio NO conoce ninguna clave secreta: solo descarga la clave PUBLICA
// del realm de Keycloak (JWKS) y verifica la firma offline. Misma filosofia que
// PlainSight (la privada nunca sale del emisor), pero con un IdP real haciendo
// rotacion/revocacion por nosotros.
//
// Sin dependencias externas: solo node:crypto + fetch (Node >= 20).

import crypto from "node:crypto";

const b64urlToBuf = (s) => Buffer.from(s.replace(/-/g, "+").replace(/_/g, "/"), "base64");
const decodeSeg = (s) => JSON.parse(b64urlToBuf(s).toString("utf8"));

let jwksCache = { url: null, keys: null, at: 0 };

async function getJwks(jwksUrl) {
  const fresh = jwksCache.url === jwksUrl && Date.now() - jwksCache.at < 5 * 60_000;
  if (fresh) return jwksCache.keys;
  const r = await fetch(jwksUrl);
  const { keys } = await r.json();
  jwksCache = { url: jwksUrl, keys, at: Date.now() };
  return keys;
}

// Devuelve { ok, claims } o { ok:false, reason }.
export async function verifyJwt(token, { jwksUrl, issuer, audience, requiredScope }) {
  if (typeof token !== "string" || token.split(".").length !== 3) {
    return { ok: false, reason: "malformed_token" };
  }
  const [h, p, sig] = token.split(".");
  let header, claims;
  try {
    header = decodeSeg(h);
    claims = decodeSeg(p);
  } catch {
    return { ok: false, reason: "bad_encoding" };
  }
  if (header.alg !== "RS256") return { ok: false, reason: "alg_not_allowed" };

  let keys;
  try {
    keys = await getJwks(jwksUrl);
  } catch {
    return { ok: false, reason: "jwks_unreachable" };
  }
  const jwk = keys.find((k) => k.kid === header.kid) || keys[0];
  if (!jwk) return { ok: false, reason: "kid_not_found" };

  let valid;
  try {
    const pub = crypto.createPublicKey({ key: jwk, format: "jwk" });
    valid = crypto.verify("RSA-SHA256", Buffer.from(`${h}.${p}`), pub, b64urlToBuf(sig));
  } catch {
    return { ok: false, reason: "verify_error" };
  }
  if (!valid) return { ok: false, reason: "invalid_signature" };

  const now = Math.floor(Date.now() / 1000);
  if (claims.exp && now > claims.exp) return { ok: false, reason: "expired", claims };
  if (issuer && claims.iss !== issuer) return { ok: false, reason: "bad_issuer", claims };
  if (audience && claims.aud !== audience && !(Array.isArray(claims.aud) && claims.aud.includes(audience)))
    return { ok: false, reason: "bad_audience", claims };
  if (requiredScope) {
    const scopes = (claims.scope || "").split(" ");
    if (!scopes.includes(requiredScope)) return { ok: false, reason: "missing_scope", claims };
  }
  return { ok: true, claims };
}

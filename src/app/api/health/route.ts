export const dynamic = "force-dynamic";

export function GET() {
  return Response.json(
    { status: "ok", revision: process.env.DEPLOY_SHA || "local" },
    { headers: { "Cache-Control": "no-store" } },
  );
}

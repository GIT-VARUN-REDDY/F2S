# Pairzee production cutover

Keep the website and Android installer pointed at their current destination until
the replacement passes the checks below. Do not substitute the push-QA database,
Firebase project, or APK for production.

1. Verify the target production Atlas database using collection metadata and
   confirm there is a recovery snapshot or export in an approved private
   destination before the first connection from the replacement service. Compare
   the existing indexes with the release schema, especially unique and TTL
   indexes. The API creates missing indexes at startup; it must not drop
   operator-managed indexes. Don't run destructive index synchronization as a
   deployment step.
2. Use a dedicated Atlas credential scoped to read/write on the approved database
   and its cluster. Allow only the verified Render outbound ranges; don't open
   Atlas to all IPs. Save the connection URI in Render only. Don't use the Atlas
   project administrator or reuse a credential from another app.
3. Use a separate Render environment group for the replacement API's Cloudinary
   credentials, not for the browser worker or a different app. Set production
   auth, mail, push, worker and TURN settings for the intended clients in their
   respective services. Keep preview chat storage disabled. If the old JWT
   secrets cannot be recovered legitimately, expect old sessions to require
   sign-in again. Do not copy secrets into source, build artifacts, or logs.
4. Before changing client routing, check the replacement's health, verify the
   expected Firebase project and push status, and test sign-in, a media upload
   and retrieval, websites' cross-origin requests and WebSocket connections,
   and paired flows using designated test accounts. Record the exact revision
   and the rollback procedure. Don't disable an old media credential until all
   legitimate uses have moved to the replacement or been decommissioned.
5. Rebuild the website with the verified API origin. For Android, set the
   production API origin, use the existing signing identity and a higher
   version code, and verify an install over the current release, closed-app
   push delivery, and calls on real Android devices before publishing.

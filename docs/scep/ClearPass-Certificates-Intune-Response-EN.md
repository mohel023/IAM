# ClearPass — Certificate requirements and Intune integration response

**Subject: RE: ClearPass – Wi-Fi and testing endpoint requirements**

Hi all,

Thank you for the detailed information. This provides a sufficient basis to prepare the ClearPass RADIUS server certificate template for the two confirmed FQDNs. The CSRs can be generated on the appliances, keeping their private keys locally.

Regarding point 4, retaining the existing device-based EAP-TLS approach is a reasonable baseline. However, authorization through Intune for Entra-joined devices must be jointly validated by the ClearPass, Intune and security teams before the design is finalized.

**François should be involved in validating the Intune SCEP and Wi-Fi profiles.** Could the ClearPass team confirm:

- The exact SAN URI format expected, including any required prefix around `{{DeviceId}}`.
- Whether the integration expects the **Intune Device ID** or the **Entra Device ID**, as these identifiers are different.
- The required Intune integration permissions and device authorization criteria.

We should distinguish the two certificate flows:

- **ClearPass server certificates:** issued by AD CS, with Server Authentication EKU and the appropriate DNS SANs.
- **Device certificates:** issued through Cloud PKI/SCEP, with Client Authentication EKU and the agreed device identifier.

For revocation checking, we will confirm the CRL endpoints and network accessibility. OCSP should only be configured if an operational responder is available.

I will confirm the availability date for AD CS and the RADIUS certificate template once the CA configuration, CRL/AIA publication and CSR signing test have been validated with the infrastructure/PKI team. This milestone will be tracked separately from device certificate readiness through Cloud PKI.

Best regards,  
Mounir

---

## Status and references

Draft response for review; publication does not send the email or confirm implementation readiness. No delivery date is committed. ClearPass integration details, identifier parsing and certificate authorization must be verified in the pilot. Existing FQDNs and device identifiers are intentionally not reproduced here.

- [Microsoft Intune SCEP certificate profiles](https://learn.microsoft.com/en-us/intune/device-configuration/certificates/scep-profiles)
- [Microsoft Cloud PKI BYOCA configuration](https://learn.microsoft.com/en-us/intune/cloud-pki/configure-byoca)

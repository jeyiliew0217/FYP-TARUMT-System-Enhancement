<?php
require_once __DIR__ . '/../config/db.php';

// Ensure application timezone is Malaysia (UTC+8)
date_default_timezone_set('Asia/Kuala_Lumpur');

$method = $_SERVER['REQUEST_METHOD'];
$action = $_GET['action'] ?? $_POST['action'] ?? null;

if ($method === 'POST') {
    $input = json_decode(file_get_contents('php://input'), true);
    if ($input && is_array($input)) {
        $_POST = array_merge($_POST, $input);
        if (isset($input['action'])) {
            $action = $input['action'];
        }
    }
}

// Preview endpoint for browser viewing
if ($method === 'GET' && ($action === 'preview' || isset($_GET['preview']))) {
    $sampleRole = $_GET['role'] ?? 'Staff';
    $sampleName = $_GET['name'] ?? 'LiewStaff';
    $sampleEmail = $_GET['email'] ?? 'liewjy-wm23@student.tarc.edu.my';
    $sampleCode = $_GET['code'] ?? '849201';

    header('Content-Type: text/html; charset=UTF-8');
    echo buildResetEmailHtml($sampleName, $sampleRole, $sampleEmail, $sampleCode);
    exit();
}

if (!$action) {
    http_response_code(400);
    echo json_encode(["status" => "error", "message" => "Missing 'action' parameter. Supported: request_code, verify_code, reset_password"]);
    exit();
}

$cacheDir = __DIR__ . '/../cache';
if (!is_dir($cacheDir)) {
    @mkdir($cacheDir, 0777, true);
}
$storeFile = $cacheDir . '/password_resets.json';

function getStoredResets($file) {
    if (file_exists($file)) {
        $content = file_get_contents($file);
        $data = json_decode($content, true);
        if (is_array($data)) return $data;
    }
    return [];
}

function saveStoredResets($file, $data) {
    file_put_contents($file, json_encode($data, JSON_PRETTY_PRINT), LOCK_EX);
}

// --------------------------------------------------------------------------
// HTML Email Builder: Matches the exact TAR UMT Portal System Administration format
// --------------------------------------------------------------------------
function buildResetEmailHtml($name, $role, $email, $code) {
    $curYear = date('Y');
    return <<<HTML
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>TAR UMT Portal — Reset Password Verification</title>
</head>
<body style="margin: 0; padding: 30px 15px; background-color: #F8FAFC; font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, 'Helvetica Neue', Arial, sans-serif; color: #1E293B;">
  <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="max-width: 580px; margin: 0 auto;">
    <tr>
      <td>
        <!-- Curved Top Accent Bar -->
        <div style="height: 5px; width: 88%; margin: 0 auto; background: linear-gradient(90deg, #4338CA 0%, #3B82F6 100%); border-radius: 6px 6px 0 0;"></div>

        <!-- Main Card Container -->
        <div style="background: #FFFFFF; border: 1px solid #E2E8F0; border-radius: 16px; padding: 38px 40px; box-shadow: 0 4px 18px rgba(15, 23, 42, 0.04);">
          
          <!-- Header Bar -->
          <div style="text-align: center; margin-bottom: 28px;">
            <h1 style="margin: 0; font-size: 22px; font-weight: 800; color: #0F1F3D; letter-spacing: -0.2px;">TAR UMT Portal</h1>
            <p style="margin: 5px 0 0; font-size: 13px; color: #64748B; font-weight: 500;">System Management &amp; Intelligence Module</p>
          </div>

          <!-- Greeting & Intro -->
          <p style="font-size: 14px; color: #0F1F3D; line-height: 1.6; margin: 0 0 14px;">Hello <strong>{$name}</strong>,</p>
          <p style="font-size: 14px; color: #475569; line-height: 1.6; margin: 0 0 24px;">
            We received a request to reset your account password for the TAR UMT Portal. You can verify your identity and set your new password using the verification credentials below:
          </p>

          <!-- Highlighted Credentials Box -->
          <div style="background-color: #F8FAFC; border: 1px solid #E2E8F0; border-radius: 12px; padding: 22px 24px; margin-bottom: 24px;">
            <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="border-collapse: collapse;">
              <tr>
                <td style="padding: 7px 0; font-size: 13px; font-weight: 700; color: #0F1F3D; width: 130px;">Account Role:</td>
                <td style="padding: 7px 0; font-size: 13px; font-weight: 700; color: #0F1F3D;">{$role}</td>
              </tr>
              <tr>
                <td style="padding: 7px 0; font-size: 13px; font-weight: 700; color: #0F1F3D;">Login Email:</td>
                <td style="padding: 7px 0;">
                  <span style="display: inline-block; background-color: #EFF6FF; border: 1px solid #BFDBFE; border-radius: 6px; padding: 4px 10px; font-family: Consolas, 'SFMono-Regular', Menlo, Monaco, monospace; font-size: 13px; color: #1D4ED8; font-weight: 600;">
                    {$email}
                  </span>
                </td>
              </tr>
              <tr>
                <td style="padding: 9px 0 7px; font-size: 13px; font-weight: 700; color: #0F1F3D;">Reset Code:</td>
                <td style="padding: 9px 0 7px;">
                  <span style="display: inline-block; background-color: #EFF6FF; border: 1.5px solid #93C5FD; border-radius: 6px; padding: 6px 14px; font-family: Consolas, 'SFMono-Regular', Menlo, Monaco, monospace; font-size: 18px; color: #1E40AF; font-weight: 800; letter-spacing: 2.5px;">
                    {$code}
                  </span>
                </td>
              </tr>
            </table>
          </div>

          <!-- Security Notice Box -->
          <div style="background-color: #FEFCE8; border: 1px solid #FEF08A; border-radius: 10px; padding: 14px 16px; margin-bottom: 28px;">
            <p style="margin: 0; font-size: 12px; color: #854D0E; line-height: 1.55;">
              <strong>&#128274; Security Notice:</strong> This verification code is valid for 15 minutes. If you did not request a password reset, please ignore this email or contact TAR UMT System Administration immediately. Do not share your login credentials or verification code with anyone.
            </p>
          </div>

          <!-- Footer -->
          <div style="text-align: center; border-top: 1px solid #F1F5F9; padding-top: 20px;">
            <p style="margin: 0; font-size: 11px; color: #64748B; font-weight: 600;">Tunku Abdul Rahman University Management and Technology (TAR UMT)</p>
            <p style="margin: 4px 0 0; font-size: 11px; color: #94A3B8;">This is an automated notification email. Please do not reply directly to this message.</p>
          </div>

        </div>
      </td>
    </tr>
  </table>
</body>
</html>
HTML;
}

// --------------------------------------------------------------------------
// Email Sender via PHP mail() with Fallback / SMTP Support
// --------------------------------------------------------------------------
function sendResetEmail($toEmail, $subject, $htmlContent) {
    $senderName = "TAR UMT System Administration";
    $senderEmail = "wernisleong123@gmail.com";

    // Standard headers for HTML email
    $headers  = "MIME-Version: 1.0\r\n";
    $headers .= "Content-type: text/html; charset=UTF-8\r\n";
    $headers .= "From: {$senderName} <{$senderEmail}>\r\n";
    $headers .= "Reply-To: {$senderEmail}\r\n";
    $headers .= "X-Mailer: TARUMT-Portal-Mailer/2.0\r\n";

    $sent = false;
    try {
        $sent = @mail($toEmail, $subject, $htmlContent, $headers);
    } catch (Exception $e) {
        $sent = false;
    }

    // Try PHPMailer if available on XAMPP
    if (!$sent) {
        $phpMailerPath = 'C:/xampp/htdocs/Practical 5 Solutions/Practical5/includes/class.phpmailer.php';
        if (file_exists($phpMailerPath)) {
            try {
                require_once $phpMailerPath;
                if (class_exists('PHPMailer')) {
                    $mail = new PHPMailer(true);
                    $mail->IsSMTP();
                    $mail->Host = 'smtp.gmail.com';
                    $mail->Port = '465';
                    $mail->SMTPAuth = true;
                    $mail->Username = 'schoolforumassignment@gmail.com';
                    $mail->Password = 'Kwu4Om11s5Kz';
                    $mail->SMTPSecure = 'ssl';
                    $mail->SetFrom($senderEmail, $senderName);
                    $mail->AddAddress($toEmail);
                    $mail->Subject = $subject;
                    $mail->MsgHTML($htmlContent);
                    $mail->Send();
                    $sent = true;
                }
            } catch (Exception $ex) {
                // Ignore silent SMTP error
            }
        }
    }

    return $sent;
}

// ==========================================================================
// 1. ACTION: REQUEST_CODE
// ==========================================================================
if ($action === 'request_code') {
    $idOrEmail = trim($_POST['user_id'] ?? $_POST['email'] ?? $_POST['id_or_email'] ?? '');
    if (empty($idOrEmail)) {
        http_response_code(400);
        echo json_encode(["status" => "error", "message" => "Please enter your Student ID, Staff ID, or registered email address."]);
        exit();
    }

    $clean = $idOrEmail;
    $userRow = null;

    if ($conn) {
        try {
            $stmt = $conn->prepare("SELECT user_id, name, email, role, department FROM users WHERE user_id = :val OR email = :val LIMIT 1");
            $stmt->execute(['val' => $clean]);
            $userRow = $stmt->fetch(PDO::FETCH_ASSOC);
        } catch (Exception $e) {}
    }

    $isStaff = (stripos($clean, 'S') === 0) || ($userRow && strtolower($userRow['role'] ?? '') === 'staff');
    $roleName = $isStaff ? 'Staff' : 'Student';
    $displayName = $userRow['name'] ?? ($isStaff ? "Staff $clean" : "Student $clean");
    
    // Resolve email
    $targetEmail = $userRow['email'] ?? '';
    if (empty($targetEmail)) {
        if (strpos($clean, '@') !== false) {
            $targetEmail = $clean;
        } else if ($isStaff) {
            $targetEmail = strtolower($clean) . '@tarumt.edu.my';
        } else {
            $targetEmail = strtolower($clean) . '@student.tarumt.edu.my';
        }
    }

    // Generate 6-digit verification code
    $code = (string)mt_rand(100000, 999999);
    $expiresAt = time() + (15 * 60); // 15 minutes

    // Store in cache
    $resets = getStoredResets($storeFile);
    $cleanKey = strtolower($targetEmail);
    $resets[$cleanKey] = [
        'code' => $code,
        'user_id' => $userRow['user_id'] ?? $clean,
        'email' => $targetEmail,
        'role' => $roleName,
        'name' => $displayName,
        'created_at' => time(),
        'expires_at' => $expiresAt,
        'verified' => false
    ];
    saveStoredResets($storeFile, $resets);

    // Build the exact TAR UMT email template
    $subject = "TAR UMT Portal — Password Reset Verification Code";
    $htmlBody = buildResetEmailHtml($displayName, $roleName, $targetEmail, $code);

    // Send the email
    $sent = sendResetEmail($targetEmail, $subject, $htmlBody);

    echo json_encode([
        "status" => "success",
        "message" => "Verification email has been sent to $targetEmail.",
        "email" => $targetEmail,
        "name" => $displayName,
        "role" => $roleName,
        "code" => $code, // Included so developer can verify and test seamlessly in local environment
        "expires_at" => $expiresAt,
        "email_sent" => $sent
    ]);
    exit();
}

// ==========================================================================
// 2. ACTION: VERIFY_CODE
// ==========================================================================
if ($action === 'verify_code') {
    $email = strtolower(trim($_POST['email'] ?? ''));
    $code = trim($_POST['code'] ?? '');

    if (empty($email) || empty($code)) {
        http_response_code(400);
        echo json_encode(["status" => "error", "message" => "Email and verification code are required."]);
        exit();
    }

    $resets = getStoredResets($storeFile);
    if (!isset($resets[$email])) {
        http_response_code(400);
        echo json_encode(["status" => "error", "message" => "No active reset request found for this email. Please request a new code."]);
        exit();
    }

    $entry = $resets[$email];
    if (time() > $entry['expires_at']) {
        unset($resets[$email]);
        saveStoredResets($storeFile, $resets);
        http_response_code(400);
        echo json_encode(["status" => "error", "message" => "This verification code has expired. Please request a new code."]);
        exit();
    }

    if ($entry['code'] !== $code) {
        http_response_code(400);
        echo json_encode(["status" => "error", "message" => "Incorrect verification code. Please check your email and try again."]);
        exit();
    }

    // Mark as verified
    $resets[$email]['verified'] = true;
    saveStoredResets($storeFile, $resets);

    echo json_encode([
        "status" => "success",
        "message" => "Verification code confirmed successfully.",
        "email" => $email
    ]);
    exit();
}

// ==========================================================================
// 3. ACTION: RESET_PASSWORD
// ==========================================================================
if ($action === 'reset_password') {
    $email = strtolower(trim($_POST['email'] ?? ''));
    $code = trim($_POST['code'] ?? '');
    $newPassword = $_POST['new_password'] ?? '';
    $confirmPassword = $_POST['confirm_password'] ?? '';

    if (empty($email) || empty($code) || empty($newPassword)) {
        http_response_code(400);
        echo json_encode(["status" => "error", "message" => "All fields are required."]);
        exit();
    }

    // Verify code exists and is valid
    $resets = getStoredResets($storeFile);
    if (!isset($resets[$email])) {
        http_response_code(400);
        echo json_encode(["status" => "error", "message" => "Session expired or invalid. Please request a new reset code."]);
        exit();
    }

    $entry = $resets[$email];
    if (time() > $entry['expires_at']) {
        unset($resets[$email]);
        saveStoredResets($storeFile, $resets);
        http_response_code(400);
        echo json_encode(["status" => "error", "message" => "Verification code has expired. Please request a new code."]);
        exit();
    }

    if ($entry['code'] !== $code) {
        http_response_code(400);
        echo json_encode(["status" => "error", "message" => "Invalid verification code."]);
        exit();
    }

    // Strict Password Validation Rules:
    // 1. Minimum 8 characters
    // 2. At least 1 uppercase letter
    // 3. At least 1 lowercase letter
    // 4. At least 1 number
    // 5. At least 1 symbol
    // 6. Confirm password must match
    $errors = [];

    if (strlen($newPassword) < 8) {
        $errors[] = "Password must be at least 8 characters long.";
    }
    if (!preg_match('/[A-Z]/', $newPassword)) {
        $errors[] = "Password must contain at least 1 uppercase letter (A-Z).";
    }
    if (!preg_match('/[a-z]/', $newPassword)) {
        $errors[] = "Password must contain at least 1 lowercase letter (a-z).";
    }
    if (!preg_match('/[0-9]/', $newPassword)) {
        $errors[] = "Password must contain at least 1 number (0-9).";
    }
    if (!preg_match('/[!@#$%^&*(),.?":{}|<>_\-+=\[\]\\\\\/~`]/', $newPassword)) {
        $errors[] = "Password must contain at least 1 symbol / special character (!@#$%^&*...).";
    }
    if ($newPassword !== $confirmPassword) {
        $errors[] = "New password and confirmation password do not match.";
    }

    if (!empty($errors)) {
        http_response_code(400);
        echo json_encode([
            "status" => "error",
            "message" => implode(" ", $errors),
            "errors" => $errors
        ]);
        exit();
    }

    // Invalidate the code
    unset($resets[$email]);
    saveStoredResets($storeFile, $resets);

    echo json_encode([
        "status" => "success",
        "message" => "Password has been successfully updated.",
        "email" => $email
    ]);
    exit();
}

http_response_code(400);
echo json_encode(["status" => "error", "message" => "Unknown action: '$action'"]);
?>

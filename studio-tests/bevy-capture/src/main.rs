#[path = "../../../.claude/engines/bevy/studio_screenshot.rs"]
mod studio_screenshot;

use std::{
    env,
    path::PathBuf,
    process::{ExitCode, Termination},
    time::Duration,
};

use bevy::prelude::*;
use studio_screenshot::StudioScreenshot;

fn main() -> ExitCode {
    let mut args = env::args_os().skip(1);
    let output = match (args.next(), args.next(), args.next()) {
        (Some(flag), Some(path), None) if flag == "--studio-screenshot" => PathBuf::from(path),
        (Some(flag), Some(path), None) if flag == "--verify-image" => {
            return match verify_image(PathBuf::from(path)) {
                Ok(()) => ExitCode::SUCCESS,
                Err(error) => {
                    eprintln!("{error}");
                    ExitCode::FAILURE
                }
            };
        }
        _ => {
            eprintln!(
                "usage: studio-bevy-capture --studio-screenshot <new.png> | --verify-image <capture.png>"
            );
            return ExitCode::FAILURE;
        }
    };

    App::new()
        .insert_resource(ClearColor(Color::srgb(0.1, 0.2, 0.35)))
        .add_plugins(DefaultPlugins.set(WindowPlugin {
            primary_window: Some(Window {
                title: "Agentic Dev Studio — Bevy capture test".into(),
                resolution: (480, 320).into(),
                ..default()
            }),
            ..default()
        }))
        .add_plugins(StudioScreenshot {
            output,
            settle: Duration::from_secs(1),
        })
        .add_systems(Startup, setup)
        .run()
        .report()
}

fn setup(mut commands: Commands) {
    commands.spawn(Camera2d);
    commands.spawn(Sprite::from_color(
        Color::srgb(0.92, 0.35, 0.14),
        Vec2::new(180., 130.),
    ));
}

fn verify_image(path: PathBuf) -> Result<(), String> {
    let pixels = image::open(&path)
        .map_err(|error| format!("could not decode {}: {error}", path.display()))?
        .to_rgb8();
    let (width, height) = pixels.dimensions();
    if width < 480 || height < 320 {
        return Err(format!("capture is too small: {width}×{height}"));
    }
    let [center_red, _, center_blue] = pixels.get_pixel(width / 2, height / 2).0;
    let [edge_red, _, edge_blue] = pixels.get_pixel(width / 8, height / 8).0;
    if center_red <= center_blue || edge_blue <= edge_red || center_red < 80 || edge_blue < 30 {
        return Err("capture does not show the warm rectangle on the blue background".into());
    }
    println!(
        "{width}×{height} PNG has the expected scene: {}",
        path.display()
    );
    Ok(())
}
